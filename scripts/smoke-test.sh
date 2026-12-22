#!/bin/bash
# End-to-end smoke test for a qinglab-jhub TEST instance (JHUB_AUTH=test).
#
#   scripts/smoke-test.sh [env-file]        (default: .env.test)
#
# Logs in with the test passwords, starts user servers, then checks: login
# rules (users.txt decides, not the hub's database), accounts and home
# permissions, umask, the default server on the basic environment, a named
# server on the user's own environment (and an extension added to it, and a
# copy in progress never used), the GPU, user kernels (and that their
# channels are Unix sockets, not TCP ports), marimo, proxied apps,
# JupyterLab's home-rooted file browser, the shared folder, the
# certificate-reload path (proxy restart), hub state, admin rights, access of
# users missing from users.txt and the shared folder across a restart, and,
# in throwaway containers, the start checks (mounts, new homes, uids).
#
# Uses the first admin, the first regular user and the first retired account
# (if any) in the instance's users.txt, as the hub reads it. It restarts the
# instance near the end, which stops user servers. What it creates (a venv, a
# kernel and a named server with its environment in the regular user's home,
# a file in the shared folder, a user known only to the hub's database, an API
# token) is removed again. It changes no permissions on existing data, except
# the mode of the shared folder's top, which it changes once to check that the
# hub sets it again at the restart. Throwaway containers get scratch folders. Needs docker, curl and python3 on the
# host, and network access for the packages it installs.
set -u
cd "$(dirname "$0")/.."
ENV_FILE="${1:-.env.test}"
[ -f "$ENV_FILE" ] || { echo "$ENV_FILE is missing"; exit 2; }
settings=$(scripts/settings.py "$ENV_FILE") || exit 2
eval "$settings"
# Only ever against a test instance: test login, 127.0.0.1 only, and folders
# other than the real ones in .env.
if [ "$JHUB_AUTH" != test ] || [ "$JHUB_BIND_IP" != 127.0.0.1 ]; then
    echo "Run this only against a test instance (JHUB_AUTH=test, JHUB_BIND_IP=127.0.0.1 in $ENV_FILE)."; exit 2
fi
if [ -f .env ] && [ "$ENV_FILE" != .env ]; then
    real=$(scripts/settings.py .env) || { echo "Compose can't read .env, so it can't be compared. Refusing."; exit 2; }
    eval "$(printf '%s\n' "$real" | sed 's/^/REAL_/')"
    for v in JHUB_HOME_DIR JHUB_SHARED_DIR JHUB_SITE_DIR; do
        r="REAL_$v"
        if [ "$(realpath -m "${!r}")" = "$(realpath -m "${!v}")" ]; then
            echo "$ENV_FILE uses the same $v as .env, which holds real data. Refusing."; exit 2
        fi
    done
fi

C=$(docker compose --env-file "$ENV_FILE" ps -q hub)
IMAGE="$JHUB_IMAGE"
H="$JHUB_HOST"; P="$JHUB_PORT"
IP=127.0.0.1
SCHEME=http; [ -n "$TLS_CERT_NAME" ] && SCHEME=https
B="$SCHEME://$H:$P"
CURL=(curl -s --max-time 30 --resolve "$H:$P:$IP")
UNLISTED=qinglab-smoke-unlisted
APP_PORT=26006
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
FAILS=0

pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; FAILS=$((FAILS+1)); }
skip() { echo "SKIP  $*"; }
check() { if eval "$2"; then pass "$1"; else fail "$1"; fi; }
json() { python3 -I -c "import json,sys; d=json.load(sys.stdin); print($1)" 2>/dev/null; }

[ -n "$C" ] || { echo "The test instance is not running: docker compose --env-file $ENV_FILE up -d"; exit 2; }
GROUP="$JHUB_SHARED_GROUP"; GID="$JHUB_SHARED_GID"
# The accounts, as the hub itself reads users.txt.
read -r ADMIN ADMIN_UID U1 U1_UID RETIRED < <(docker exec "$C" /opt/jupyterhub/venv/bin/python -I -c '
from qinglab_jhub import USERS_FILE, accounts
users = accounts.load(USERS_FILE)
admin = next(u for u in users if u.admin)
user = next((u for u in users if not (u.admin or u.retired)), None)
retired = next((u.name for u in users if u.retired), "-")
print(admin.name, admin.uid, user.name if user else "-", user.uid if user else "-", retired)')
if [ -z "${ADMIN:-}" ] || [ "${U1:--}" = - ]; then
    echo "users.txt needs at least one admin and one regular user for this test."; exit 2
fi
echo "Testing $B (project $COMPOSE_PROJECT_NAME) with admin '$ADMIN' and user '$U1'"

login() {  # user password -> HTTP status of the login POST
    rm -f "$TMP/$1"
    "${CURL[@]}" -c "$TMP/$1" -b "$TMP/$1" -o /dev/null "$B/hub/login"
    local x; x=$(awk '$6=="_xsrf"{print $7}' "$TMP/$1" | tail -1)
    "${CURL[@]}" -c "$TMP/$1" -b "$TMP/$1" -o /dev/null -w '%{http_code}' -X POST "$B/hub/login" \
        --data-urlencode "username=$1" --data-urlencode "password=$2" --data-urlencode "_xsrf=$x"
}
api() { "${CURL[@]}" -H "Authorization: token $TOKEN" "$@"; }
# A user's servers: "" is the default server, any other name a named server.
server_url() { if [ -n "${2:-}" ]; then echo "$B/hub/api/users/$1/servers/$2"; else echo "$B/hub/api/users/$1/server"; fi; }
ready() { api "$B/hub/api/users/$1" | json "d['servers'].get('${2:-}',{}).get('ready',False)"; }
start_server() {  # user [server name]
    api -o /dev/null -X POST "$(server_url "$@")"
    for i in $(seq 1 60); do [ "$(ready "$@")" = True ] && break; sleep 2; done
}
stop_server() {  # user [server name]
    api -o /dev/null -X DELETE "$(server_url "$@")"
    for i in $(seq 1 30); do [ "$(api "$B/hub/api/users/$1" | json "'${2:-}' in d['servers']")" = False ] && break; sleep 1; done
}
server_envs() {  # the environments a user's running servers come from
    docker exec "$C" pgrep -u "$1" -a -f bin/jupyterhub-singleuser | grep -o '[^ ]*/bin/jupyterhub-singleuser' \
        | sed 's#/bin/jupyterhub-singleuser$##' | sort -u | paste -sd, -
}

echo "== HTTPS and login"
code=$("${CURL[@]}" -o /dev/null -w '%{http_code}' "$B/hub/health")
check "hub answers at $B (HTTP $code)" '[ "$code" = 200 ]'
check "$U1 (listed user) logs in" '[ "$(login "$U1" "$JHUB_TEST_PASSWORD")" = 302 ]'
check "an unlisted name is refused" '[ "$(login "$UNLISTED" "$JHUB_TEST_PASSWORD")" = 403 ]'
check "admin $ADMIN is refused with the user password" '[ "$(login "$ADMIN" "$JHUB_TEST_PASSWORD")" = 403 ]'
check "admin $ADMIN logs in with the admin password" '[ "$(login "$ADMIN" "$JHUB_TEST_ADMIN_PASSWORD")" = 302 ]'
if [ "$RETIRED" != - ]; then
    check "retired account $RETIRED is refused" '[ "$(login "$RETIRED" "$JHUB_TEST_PASSWORD")" = 403 ]'
else
    skip "retired accounts: users.txt has none"
fi

x=$(awk '$6=="_xsrf"{print $7}' "$TMP/$ADMIN" | tail -1)
TOK=$("${CURL[@]}" -c "$TMP/$ADMIN" -b "$TMP/$ADMIN" -H "X-XSRFToken: $x" -H "Content-Type: application/json" \
    -X POST "$B/hub/api/users/$ADMIN/tokens" -d '{"note":"qinglab-jhub smoke test","expires_in":3600}')
TOKEN=$(printf '%s' "$TOK" | json 'd["token"]'); TOKEN_ID=$(printf '%s' "$TOK" | json 'd["id"]')
if [ -z "$TOKEN" ]; then fail "admin can create an API token (needed for the remaining checks)"; exit 1; fi
pass "admin can create an API token"

# A user the hub's database knows, but users.txt doesn't (as after deleting a
# line), can't log in; their API token stops working at the restart below.
DBONLY=qinglab-smoke-dbonly
code=$(api -o /dev/null -w '%{http_code}' -X POST "$B/hub/api/users/$DBONLY")
check "(setup) the hub's database gets a user that users.txt doesn't list (HTTP $code)" '[ "$code" = 201 ]'
check "that user is refused at login" '[ "$(login "$DBONLY" "$JHUB_TEST_PASSWORD")" = 403 ]'
DBTOKEN=$(api -X POST -H "Content-Type: application/json" -d '{"note":"qinglab-jhub smoke test","expires_in":3600}' \
    "$B/hub/api/users/$DBONLY/tokens" | json 'd["token"]')
dbonly_api() { "${CURL[@]}" -H "Authorization: token $DBTOKEN" -o /dev/null -w '%{http_code}' "$B/hub/api/users/$DBONLY"; }
code=$(dbonly_api)
check "(setup) that user's API token works until the restart (HTTP $code)" '[ "$code" = 200 ]'

echo "== User servers"
for u in "$U1" "$ADMIN"; do start_server "$u"; done
check "both user servers start" '[ "$(ready "$U1")" = True ] && [ "$(ready "$ADMIN")" = True ]'
for u in "$U1" "$ADMIN"; do
    e=$(server_envs "$u")
    check "$u's default server runs the basic environment ($e)" '[ "$e" = /opt/jupyterhub/venv ]'
done
code=$(api -o /dev/null -w '%{http_code}' "$B/user/$U1/api/status")
check "$U1's server answers through the proxy (HTTP $code)" '[ "$code" = 200 ]'

echo "== Accounts, homes, umask"
for pair in "$U1:$U1_UID" "$ADMIN:$ADMIN_UID"; do
    u=${pair%%:*}; uid=${pair##*:}; idu=$(docker exec "$C" id "$u")
    check "$u is uid $uid and in group $GROUP" '[[ "$idu" == *"uid=$uid("* && "$idu" == *"($GROUP)"* ]]'
    st=$(docker exec "$C" stat -c '%u %a' "/home/$u")
    check "/home/$u is owned by $uid ($st)" '[ "${st%% *}" = "$uid" ]'
done
check "$ADMIN cannot read $U1's home" '! docker exec -u "$ADMIN" "$C" ls "/home/$U1" >/dev/null 2>&1'
pid=$(docker exec "$C" pgrep -u "$U1" -f jupyterhub-singleuser | head -1)
um=$([ -n "$pid" ] && docker exec "$C" awk '/^Umask/{print $2}' "/proc/$pid/status")
check "user servers run with umask 0002 ($um)" '[ "$um" = 0002 ]'

echo "== JupyterLab file browser"
docker exec -u "$U1" "$C" bash -c 'echo x > ~/qinglab-smoke-root.txt'
code=$(api -o /dev/null -w '%{http_code}' "$B/user/$U1/api/contents/qinglab-smoke-root.txt")
check "the file browser's top is $U1's home, not / (HTTP $code)" '[ "$code" = 200 ]'
docker exec -u "$U1" "$C" rm -f "/home/$U1/qinglab-smoke-root.txt"
if docker exec -u "$U1" "$C" test -L "/home/$U1/shared"; then
    t=$(api "$B/user/$U1/api/contents/shared" | json 'd["type"]')
    check "~/shared opens the shared folder ($t)" '[ "$t" = directory ]'
else
    skip "~/shared: $U1's home has no shared link (new homes get one; see docs/user-guide.md)"
fi

echo "== GPU"
if docker exec "$C" sh -c 'command -v nvidia-smi' >/dev/null 2>&1; then
    gpu=$(docker exec -u "$U1" "$C" nvidia-smi -L 2>&1 | head -1)
    check "the GPU is visible to $U1 ($gpu)" '[[ "$gpu" == GPU* ]]'
else
    skip "no GPU in this container (compose.gpu.yaml not enabled)"
fi

echo "== User environments"
docker exec -u "$U1" "$C" bash -lc 'rm -rf ~/.qinglab-smoke-venv; uv venv -q ~/.qinglab-smoke-venv --python /usr/bin/python3 && uv pip install -q --python ~/.qinglab-smoke-venv/bin/python ipykernel && ~/.qinglab-smoke-venv/bin/python -m ipykernel install --user --name qinglab-smoke >/dev/null' 2>&1 | tail -2
ks=$(api "$B/user/$U1/api/kernelspecs" | json '" ".join(sorted(d["kernelspecs"]))')
check "a uv venv in the home becomes a kernel ($ks)" '[[ " $ks " == *" qinglab-smoke "* ]]'
# The default kernel runs from the server's environment, a venv kernel from its venv.
# Code runs through the connection file the user's server wrote for the kernel.
for k in python3 qinglab-smoke; do
    want=/opt/jupyterhub/venv/bin/python; [ "$k" = qinglab-smoke ] && want="/home/$U1/.qinglab-smoke-venv/bin/python"
    kid=$(api -X POST -H "Content-Type: application/json" -d "{\"name\":\"$k\"}" "$B/user/$U1/api/kernels" | json 'd["id"]')
    read -r tr exe < <(docker exec -u "$U1" "$C" /opt/jupyterhub/venv/bin/python -I -c '
import os, sys
from jupyter_client import BlockingKernelClient
from jupyter_core.paths import jupyter_runtime_dir
kc = BlockingKernelClient(connection_file=os.path.join(jupyter_runtime_dir(), f"kernel-{sys.argv[1]}.json"))
kc.load_connection_file(); kc.start_channels(); kc.wait_for_ready(timeout=60)
print(kc.transport, end=" ", flush=True)
kc.execute_interactive("import sys; print(sys.executable)", timeout=30,
    output_hook=lambda m: m["msg_type"] == "stream" and print(m["content"]["text"].strip()))
' "$kid" 2>/dev/null)
    check "kernel $k runs code with $want ($exe)" '[ "$exe" = "$want" ]'
    # Kernel channels are Unix sockets in the user's private runtime folder,
    # not TCP ports other accounts could connect to. (ipykernel still opens one
    # receive-only TCP pipe for output from forked subprocesses; it rejects
    # messages that lack a per-kernel secret.)
    check "kernel $k uses Unix sockets, not TCP ports ($tr)" '[ "$tr" = ipc ]'
    [ -n "$kid" ] && api -o /dev/null -X DELETE "$B/user/$U1/api/kernels/$kid"
done

echo "== Named servers: the user's own environments"
NS=qinglab-smoke; NENV="/home/$U1/.jupyter-envs/$NS"
start_server "$U1" "$NS"
check "$U1 runs a named server '$NS' next to the default one" '[ "$(ready "$U1" "$NS")" = True ] && [ "$(ready "$U1")" = True ]'
e=$(server_envs "$U1")
check "it runs from $U1's own copy of the basic environment ($e)" '[[ ",$e," == *",$NENV,"* ]]'
owner=$(docker exec "$C" stat -c %U "$NENV")
check "the copy belongs to $U1 ($owner)" '[ "$owner" = "$U1" ]'
docker exec -u "$U1" "$C" bash -lc "uv pip install -q --python $NENV/bin/python jupyter-resource-usage" 2>&1 | tail -2
stop_server "$U1" "$NS"; start_server "$U1" "$NS"
code=$(api -o /dev/null -w '%{http_code}' "$B/user/$U1/$NS/api/metrics/v1")
check "an extension $U1 added to it loads in that server (HTTP $code)" '[ "$code" = 200 ]'
code=$(api -o /dev/null -w '%{http_code}' "$B/user/$U1/api/metrics/v1")
check "and not in the default server's basic environment (HTTP $code)" '[ "$code" = 404 ]'
stop_server "$U1" "$NS"
api -o /dev/null -X DELETE -H "Content-Type: application/json" -d '{"remove": true}' "$(server_url "$U1" "$NS")"
# While a first copy is in progress, or after one was interrupted, the
# environment's .partial folder exists, and the server refuses to start.
BUSY=qinglab-smoke-busy; BUSY_PARTIAL="/home/$U1/.jupyter-envs/$BUSY.partial"
docker exec -u "$U1" "$C" mkdir -p "$BUSY_PARTIAL"
api -o /dev/null -X POST "$(server_url "$U1" "$BUSY")"
# The start page shows the hub's progress messages.
msg=$(api -N --max-time 10 "$(server_url "$U1" "$BUSY")/progress" | grep -m1 '"failed": true')
check "a named server whose environment copy isn't finished refuses to start, and says why" \
    '[[ "$msg" == *"$BUSY.partial exists"* ]] && ! docker exec "$C" test -e "/home/$U1/.jupyter-envs/$BUSY"'
api -o /dev/null -X DELETE -H "Content-Type: application/json" -d '{"remove": true}' "$(server_url "$U1" "$BUSY")"
docker exec -u "$U1" "$C" rmdir "$BUSY_PARTIAL"

echo "== marimo and proxied apps"
sp=$(api "$B/user/$U1/server-proxy/servers-info" | json '" ".join(s["name"] for s in d["server_processes"])')
check "marimo is in the launcher ($sp)" '[[ "$sp" == *marimo* ]]'
docker exec -d -u "$U1" "$C" python3 -m http.server "$APP_PORT" --directory /tmp >/dev/null; sleep 2
code=$(api -o /dev/null -w '%{http_code}' "$B/user/$U1/proxy/$APP_PORT/")
check "an app on port $APP_PORT opens through the hub (HTTP $code)" '[ "$code" = 200 ]'
code=$("${CURL[@]}" -o /dev/null -w '%{http_code}' "$B/user/$U1/proxy/$APP_PORT/")
check "the same app is not served without login (HTTP $code)" '[ "$code" != 200 ]'
docker exec "$C" pkill -u "$U1" -f "http.server $APP_PORT" || true

echo "== Shared folder"
# Set by the hub at start (docs/setup.md, section 6): owner = the first admin,
# group = the shared group, mode 3775 (setgid: new entries join the group;
# sticky: only an entry's creator or the folder owner can rename or delete it).
WANT="$ADMIN_UID $GID 3775"
sh_st=$(docker exec "$C" stat -c '%u %g %a' /mnt/shared)
check "/mnt/shared is owned by $ADMIN, group $GROUP, mode 3775 (is: $sh_st)" '[ "$sh_st" = "$WANT" ]'
if [ "$sh_st" = "$WANT" ]; then
    du=/mnt/shared/.qinglab-smoke-$U1; da=/mnt/shared/.qinglab-smoke-$ADMIN; f=$du/notes.txt
    cleanup_shared() {
        docker exec "$C" rm -f "$f" "$da/from-$U1" 2>/dev/null
        docker exec "$C" rmdir "$du" "$da" "$da-renamed" 2>/dev/null
    }
    cleanup_shared
    docker exec -u "$U1" "$C" bash -c "umask 002; mkdir $du"
    docker exec -u "$ADMIN" "$C" bash -c "umask 002; mkdir $da"
    st=$(docker exec "$C" stat -c '%G %a' "$du")
    check "a new shared folder belongs to $GROUP, group-writable, setgid ($st)" '[ "$st" = "$GROUP 2775" ]'
    docker exec -u "$U1" "$C" bash -c "umask 002; echo from-$U1 > $f"
    st=$(docker exec "$C" stat -c '%G %a' "$f")
    check "a new file in it belongs to $GROUP and is group-writable ($st)" '[ "$st" = "$GROUP 664" ]'
    check "$ADMIN can edit $U1's file in $U1's folder" 'docker exec -u "$ADMIN" "$C" bash -c "echo from-$ADMIN >> $f"'
    check "$U1 can add files in $ADMIN's folder" 'docker exec -u "$U1" "$C" bash -c "umask 002; echo x > $da/from-$U1"'
    check "$U1 cannot rename $ADMIN's top-level folder" '! docker exec -u "$U1" "$C" mv "$da" "$da-renamed" 2>/dev/null'
    docker exec "$C" rm -f "$da/from-$U1"
    check "$U1 cannot delete $ADMIN's top-level folder" '! docker exec -u "$U1" "$C" rmdir "$da" 2>/dev/null'
    docker exec "$C" rm -f "$f"
    check "$ADMIN (owner of /mnt/shared) can delete $U1's top-level folder" 'docker exec -u "$ADMIN" "$C" rmdir "$du"'
    cleanup_shared
else
    skip "shared-folder behaviour: needs /mnt/shared set as above"
fi

echo "== Certificate reload (proxy restart) keeps sessions"
# The same command as the certbot hook (scripts/install-cert-hooks.sh).
PROXY_PID="$PROXY_PID_FILE"
before_user=$(docker exec "$C" pgrep -u "$U1" -f jupyterhub-singleuser | head -1)
before_proxy=$(docker exec "$C" cat "$PROXY_PID")
docker exec "$C" pkill -F "$PROXY_PID"; sleep 12
after_proxy=$(docker exec "$C" cat "$PROXY_PID")
after_user=$(docker exec "$C" pgrep -u "$U1" -f jupyterhub-singleuser | head -1)
check "the hub restarted the proxy (pid $before_proxy -> $after_proxy)" '[ -n "$after_proxy" ] && [ "$after_proxy" != "$before_proxy" ]'
check "$U1's server kept running (pid $before_user -> $after_user)" '[ -n "$before_user" ] && [ "$before_user" = "$after_user" ]'
code=$(api -o /dev/null -w '%{http_code}' "$B/user/$U1/api/status")
check "routes were restored (HTTP $code)" '[ "$code" = 200 ]'

echo "== Hub state, admin rights and the shared folder across a restart"
# Change the top of the shared folder by hand, and make $U1 an admin through
# the hub's API; at the restart, the hub must set both back as configured.
docker exec "$C" chmod 0775 /mnt/shared
api -o /dev/null -X PATCH -H "Content-Type: application/json" -d '{"admin": true}' "$B/hub/api/users/$U1"
a=$(api "$B/hub/api/users/$U1" | json 'd["admin"]')
check "(setup) $U1 was made an admin through the API ($a)" '[ "$a" = True ]'
docker compose --env-file "$ENV_FILE" restart >/dev/null 2>&1
for i in $(seq 1 30); do [ "$("${CURL[@]}" -o /dev/null -w '%{http_code}' "$B/hub/health")" = 200 ] && break; sleep 2; done
who=$(api "$B/hub/api/user" | json 'd["name"]')
check "the API token still works after a restart ($who)" '[ "$who" = "$ADMIN" ]'
a=$(api "$B/hub/api/users/$U1" | json '"admin" in d["roles"]')
check "$U1 is no admin after the restart, as users.txt says (admin role: $a)" '[ "$a" = False ]'
code=$("${CURL[@]}" -b "$TMP/$U1" -o /dev/null -w '%{http_code}' "$B/hub/admin")
check "and $U1's session can't open the admin page (HTTP $code)" '[ "$code" = 403 ]'
code=$(dbonly_api)
check "the API token of the user users.txt doesn't list stopped working (HTTP $code)" '[ "$code" = 403 ]'
api -o /dev/null -X DELETE "$B/hub/api/users/$DBONLY"
st=$(docker exec "$C" stat -c '%u %g %a' /mnt/shared)
check "the hub sets the top of the shared folder again at start ($st)" '[ "$st" = "$WANT" ]'

echo "== Container start checks (throwaway containers)"
mkdir "$TMP/empty-home"
out=$(docker run --rm -e JHUB_SHARED_GROUP="$GROUP" -e JHUB_SHARED_GID="$GID" -v "$TMP/empty-home:/home" -v "$JHUB_SHARED_DIR:/mnt/shared:ro" -v "$JHUB_SITE_DIR:/srv/jhub:ro" "$IMAGE" 2>&1); rc=$?
check "an unmounted home makes the container refuse to start (exit $rc)" '[ $rc -ne 0 ] && [[ "$out" == *"Refusing to start"* ]]'
check "nothing is created in the empty folder" '[ -z "$(ls -A "$TMP/empty-home")" ]'
# Scratch home and shared folders, and a users.txt given as the only argument.
# The new account gets the uid of whoever runs this test, so it can clean up.
mkdir -p "$TMP/new/home" "$TMP/new/shared"
touch "$TMP/new/home/.qinglab-jhub-home" "$TMP/new/shared/.qinglab-jhub-shared"
NEW_UID=$(id -u); [ "$NEW_UID" -ge 1000 ] || NEW_UID=1000
start_with() {  # users.txt lines -> the start's output; exit code of the start
    printf '%s\n' "$@" > "$TMP/new/users.txt"
    docker run --rm -e JHUB_SHARED_GROUP="$GROUP" -e JHUB_SHARED_GID="$GID" -v "$TMP/new/home:/home" \
        -v "$TMP/new/shared:/mnt/shared" -v "$TMP/new/users.txt:/srv/jhub/users.txt:ro" "$IMAGE" true 2>&1
}
out=$(start_with "qinglab-smoke $NEW_UID admin"); rc=$?
st=$(stat -c '%u %a' "$TMP/new/home/qinglab-smoke" 2>/dev/null); ln=$(readlink "$TMP/new/home/qinglab-smoke/shared")
check "a new account gets a private home ($st) with the link shared -> $ln (exit $rc)" '[ $rc = 0 ] && [ "$st" = "$NEW_UID 750" ] && [ "$ln" = /mnt/shared ]'
out=$(start_with "qinglab-smoke $NEW_UID admin" "qinglab-smoke-old $GID retired"); rc=$?
check "a uid that is the shared group's number is refused, retired or not (exit $rc)" '[ $rc -ne 0 ] && [[ "$out" == *"number of group"* ]]'

echo "== Cleanup"
docker exec -u "$U1" "$C" bash -lc 'rm -rf ~/.qinglab-smoke-venv ~/.local/share/jupyter/kernels/qinglab-smoke ~/.jupyter-envs/qinglab-smoke; rmdir ~/.jupyter-envs 2>/dev/null'
[ -n "$TOKEN_ID" ] && api -o /dev/null -X DELETE "$B/hub/api/users/$ADMIN/tokens/$TOKEN_ID"
echo "removed the test venv, kernel, named server environment and API token"
echo
if [ "$FAILS" = 0 ]; then echo "ALL CHECKS PASSED"; else echo "$FAILS CHECK(S) FAILED"; exit 1; fi

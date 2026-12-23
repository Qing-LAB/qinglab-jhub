#!/bin/bash
# End-to-end smoke test for a qinglab-jhub TEST instance (JHUB_AUTH=test).
#
#   scripts/smoke-test.sh [env-file]        (default: .env.test)
#
# Logs in with the test passwords, starts user servers, then checks: login
# rules (users.txt decides, not the hub's database), home privacy, the
# default server on the basic environment landing in JupyterLab, a named
# server on the user's own environment (an extension added to it, its
# kernels, and the message when its environment copy isn't finished), the
# GPU, kernels of a uv venv and a conda environment, a mamba environment in
# the home, user kernels on Unix sockets, a marimo notebook running in the
# environment chosen for it, proxied apps, JupyterLab's home-rooted file
# browser, the shared folder, the certificate-reload path (proxy restart),
# hub state, admin rights and access across a recreate of the container,
# and, in throwaway containers, the start's checks (mounts, new and existing
# homes, a home's owner and the restart after that refusal, uids), the hub's
# database upgrade after an update, and the CAS login plugin.
#
# Uses the first admin, the first regular user and the first retired account
# (if any) in the instance's users.txt, as the hub reads it. It recreates the
# instance's container near the end, which stops user servers. What it
# creates (a venv, conda and mamba environments, kernels, a marimo notebook
# and a named server with its environment in the regular user's home, files
# in the shared folder, a user known only to the hub's database, an API
# token) is removed again; the tools' own caches, settings and state (hidden
# folders such as ~/.cache and ~/.conda) stay in that home, for the next run.
# It changes no permissions on existing data, except the mode of the shared
# folder's top, which it changes once to check that the hub sets it again at
# the start. Throwaway containers mount scratch folders; one mounts the
# instance's shared and site folders read-only. Needs docker, curl and
# python3 on the host, and network access for the packages it installs.
set -u
cd "$(dirname "$0")/.."
ENV_FILE="${1:-.env.test}"
settings=$(scripts/settings.py "$ENV_FILE") || exit 2
eval "$settings"
# Only ever against a test instance: test login, 127.0.0.1 only, and folders
# other than the real ones in .env.
if [ "$JHUB_AUTH" != test ] || [ "$JHUB_BIND_IP" != 127.0.0.1 ]; then
    echo "Run this only against a test instance (JHUB_AUTH=test, JHUB_BIND_IP=127.0.0.1 in $ENV_FILE; docs/setup.md, section 7)."; exit 2
fi
if [ -f .env ] && [ "$ENV_FILE" != .env ]; then
    real=$(scripts/settings.py .env) || { echo "Compose can't read .env, so it can't be compared. Refusing."; exit 2; }
    eval "$(printf '%s\n' "$real" | sed 's/^/REAL_/')"
    for v in JHUB_HOME_DIR JHUB_SHARED_DIR JHUB_SITE_DIR; do
        r="REAL_$v"
        if [ "$(realpath -m "${!r}")" = "$(realpath -m "${!v}")" ]; then
            echo "$ENV_FILE uses the same $v as .env, which holds real data: give the test instance its own folders (docs/setup.md, section 7). Refusing."; exit 2
        fi
    done
fi

C=$(docker compose --env-file "$ENV_FILE" ps -q hub)
IMAGE="$JHUB_IMAGE"
H="$JHUB_HOST"; P="$JHUB_PORT"
IP="$JHUB_BIND_IP"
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
read -r ADMIN ADMIN_UID U1 RETIRED < <(docker exec "$C" /opt/jupyterhub/venv/bin/python -I -c '
from qinglab_jhub import USERS_FILE, accounts
users = accounts.load(USERS_FILE)
admin = next(u for u in users if u.admin)
user = next((u for u in users if not (u.admin or u.retired)), None)
retired = next((u.name for u in users if u.retired), "-")
print(admin.name, admin.uid, user.name if user else "-", retired)')
if [ -z "${ADMIN:-}" ] || [ "${U1:--}" = - ]; then
    echo "Couldn't read the test instance's accounts. If its hub keeps restarting, its log says why: docker compose --env-file $ENV_FILE logs hub. Otherwise its users.txt ($JHUB_SITE_DIR/users.txt) needs at least one admin and one regular user (docs/setup.md, section 7)."; exit 2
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
# line), can't log in; their API token stops working at the recreate below.
DBONLY=qinglab-smoke-dbonly
code=$(api -o /dev/null -w '%{http_code}' -X POST "$B/hub/api/users/$DBONLY")
check "(setup) the hub's database gets a user that users.txt doesn't list (HTTP $code)" '[ "$code" = 201 ]'
check "that user is refused at login" '[ "$(login "$DBONLY" "$JHUB_TEST_PASSWORD")" = 403 ]'
DBTOKEN=$(api -X POST -H "Content-Type: application/json" -d '{"note":"qinglab-jhub smoke test","expires_in":3600}' \
    "$B/hub/api/users/$DBONLY/tokens" | json 'd["token"]')
dbonly_api() { "${CURL[@]}" -H "Authorization: token $DBTOKEN" -o /dev/null -w '%{http_code}' "$B/hub/api/users/$DBONLY"; }
code=$(dbonly_api)
check "(setup) that user's API token works until the recreate (HTTP $code)" '[ "$code" = 200 ]'

echo "== User servers"
start_server "$U1"
check "$U1's server starts" '[ "$(ready "$U1")" = True ]'
e=$(server_envs "$U1")
check "the default server runs the basic environment ($e)" '[ "$e" = /opt/jupyterhub/venv ]'
# The landing page is jupyterhub-singleuser's own choice: JupyterLab.
r=$(api -L -o /dev/null -w '%{http_code} %{url_effective}' "$B/user/$U1/")
check "opening $U1's server lands in JupyterLab ($r)" '[ "$r" = "200 $B/user/$U1/lab" ]'
check "$ADMIN cannot read $U1's home" '! docker exec -u "$ADMIN" "$C" ls "$HOME_ROOT/$U1" >/dev/null 2>&1'

echo "== JupyterLab file browser"
docker exec -u "$U1" "$C" bash -c 'echo x > ~/qinglab-smoke-root.txt'
code=$(api -o /dev/null -w '%{http_code}' "$B/user/$U1/api/contents/qinglab-smoke-root.txt")
check "the file browser's top is $U1's home, not / (HTTP $code)" '[ "$code" = 200 ]'
docker exec -u "$U1" "$C" rm -f "$HOME_ROOT/$U1/qinglab-smoke-root.txt"
SHARED_LINK=no
if docker exec -u "$U1" "$C" test -L "$HOME_ROOT/$U1/shared"; then
    SHARED_LINK=yes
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
# A uv venv and a conda environment, made and registered as kernels in a
# login shell, as a terminal is, the way docs/user-guide.md says ("Your own
# Python environments"), except that the venv uses the image's Python, so
# nothing is downloaded for it. The venv also gets marimo at the server's
# version, as its "marimo" section says.
docker exec -u "$U1" "$C" bash -lc 'rm -rf ~/.qinglab-smoke-venv; uv venv -q ~/.qinglab-smoke-venv --python /usr/bin/python3 && uv pip install -q --python ~/.qinglab-smoke-venv/bin/python ipykernel "marimo==$(/opt/jupyterhub/venv/bin/marimo --version)" && ~/.qinglab-smoke-venv/bin/python -m ipykernel install --user --name qinglab-smoke >/dev/null' 2>&1 | tail -2
docker exec -u "$U1" "$C" bash -lc 'conda env remove -q -y -n qinglab-smoke-conda >/dev/null 2>&1; conda create -q -y -n qinglab-smoke-conda python=3.12 ipykernel >/dev/null && ~/.conda/envs/qinglab-smoke-conda/bin/python -m ipykernel install --user --name qinglab-smoke-conda >/dev/null' 2>&1 | tail -2
# mamba, which terminals also offer, puts a user's environment in ~/.conda as
# conda does (docs/user-guide.md, its conda section); otherwise it fails on
# /opt/conda. Its packages are already in ~/.conda/pkgs from the line above.
mp=$(docker exec -u "$U1" "$C" bash -lc 'conda env remove -q -y -n qinglab-smoke-mamba >/dev/null 2>&1; mamba create -y -n qinglab-smoke-mamba python=3.12 >/dev/null 2>&1 && ~/.conda/envs/qinglab-smoke-mamba/bin/python -c "import sys; print(sys.prefix)"')
check "mamba creates $U1's environment in ~/.conda/envs ($mp)" '[ "$mp" = "$HOME_ROOT/$U1/.conda/envs/qinglab-smoke-mamba" ]'

echo "== Named servers: the user's own environments"
NS=qinglab-smoke; NENV="$HOME_ROOT/$U1/.jupyter-envs/$NS"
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
# Its built-in kernel runs from its environment, and the kernels the user
# registered from their uv venv and conda environment run from those, in the
# user's home: otherwise conda is missing from terminals, or an environment
# lands outside the home and is lost at the next recreate. Each is reached
# through the connection file the server wrote; channels are Unix sockets.
transports=""
for row in "python3 $NENV/bin/python" "qinglab-smoke $HOME_ROOT/$U1/.qinglab-smoke-venv/bin/python" \
           "qinglab-smoke-conda $HOME_ROOT/$U1/.conda/envs/qinglab-smoke-conda/bin/python"; do
    read -r k want <<<"$row"
    kid=$(api -X POST -H "Content-Type: application/json" -d "{\"name\":\"$k\"}" "$B/user/$U1/$NS/api/kernels" | json 'd["id"]')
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
    check "in '$NS', kernel $k runs code with $want ($exe)" '[ "$exe" = "$want" ]'
    transports="$transports $tr"
    [ -n "$kid" ] && api -o /dev/null -X DELETE "$B/user/$U1/$NS/api/kernels/$kid"
done
# (ipykernel still opens one receive-only TCP pipe for output from forked
# subprocesses; it rejects messages that lack a per-kernel secret.)
check "kernel channels are Unix sockets, not TCP ports other accounts could reach ($transports)" '[ "$transports" = " ipc ipc ipc" ]'
stop_server "$U1" "$NS"
api -o /dev/null -X DELETE -H "Content-Type: application/json" -d '{"remove": true}' "$(server_url "$U1" "$NS")"
# While a first copy is in progress, or after one was interrupted, the
# environment's .partial folder exists, and the server refuses to start. A
# person who clicks "start" must see which folder to wait for or delete.
BUSY=qinglab-smoke-busy; BUSY_PARTIAL="$HOME_ROOT/$U1/.jupyter-envs/$BUSY.partial"
docker exec -u "$U1" "$C" mkdir -p "$BUSY_PARTIAL"
code=$("${CURL[@]}" -b "$TMP/$U1" -o "$TMP/spawn-page" -w '%{http_code}' "$B/hub/spawn/$U1/$BUSY")
page=$(cat "$TMP/spawn-page")
# The spawn page waits one second for the start; a refusal that comes later
# finds it redirected to the pending page, whose progress feed shows it.
[ "$code" = 302 ] && page=$(api "$(server_url "$U1" "$BUSY")/progress")
check "starting a named server whose environment copy isn't finished shows which folder to wait for" \
    '[[ "$page" == *".jupyter-envs/$BUSY.partial"* ]] && ! docker exec "$C" test -e "$HOME_ROOT/$U1/.jupyter-envs/$BUSY"'
api -o /dev/null -X DELETE -H "Content-Type: application/json" -d '{"remove": true}' "$(server_url "$U1" "$BUSY")"
docker exec -u "$U1" "$C" rmdir "$BUSY_PARTIAL"

echo "== marimo and proxied apps"
# A marimo notebook created for a registered environment, as the launcher
# does, must run in that environment (docs/user-guide.md, "marimo"):
# otherwise marimo silently runs it in a sandbox without the user's packages.
# The launcher asks the server which environment a kernel runs (resolve-kernel)
# and writes it into the new notebook's header (create-stub); opening the
# notebook starts marimo and the notebook's kernel.
MDIR=qinglab-smoke-marimo; MNB="$MDIR/notebook.py"
docker exec -u "$U1" "$C" mkdir -p "$HOME_ROOT/$U1/$MDIR"
venv=$(api -X POST -d '{"kernel": "qinglab-smoke"}' "$B/user/$U1/marimo-tools/resolve-kernel" | json 'd["venv"]')
api -o /dev/null -X POST -d "{\"path\": \"$MNB\", \"venv\": \"$venv\"}" "$B/user/$U1/marimo-tools/create-stub"
kexe=$(docker exec -u "$U1" -e QS_TOKEN="$TOKEN" "$C" /opt/jupyterhub/venv/bin/python -I -c '
import asyncio, os, subprocess, sys, time
from tornado.httpclient import HTTPRequest
from tornado.websocket import websocket_connect
scheme, user, notebook = sys.argv[1:]
ws_scheme = "wss" if scheme == "https" else "ws"
url = f"{ws_scheme}://127.0.0.1:8000/user/{user}/marimo/ws?session_id=qinglab-smoke&file={notebook}"
async def main():
    ws = await websocket_connect(HTTPRequest(url, headers={"Authorization": "token " + os.environ["QS_TOKEN"]},
                                             validate_cert=False, connect_timeout=120, request_timeout=120))
    end = time.monotonic() + 120
    while time.monotonic() < end:
        # [m]: the pattern must not match this script, whose command line holds it.
        kernel = subprocess.run(["pgrep", "-u", user, "-a", "-f", r"[m]arimo\._ipc\.launch_kernel"],
                                capture_output=True, text=True).stdout.split()
        if kernel:
            print(kernel[1]); return
        try:
            if await asyncio.wait_for(ws.read_message(), 2) is None:
                await asyncio.sleep(2)
        except asyncio.TimeoutError:
            pass
asyncio.run(main())
' "$SCHEME" "$U1" "$MNB" 2>/dev/null)
check "a marimo notebook made for kernel qinglab-smoke runs in that environment ($venv: $kexe)" \
    '[ "$venv" = "$HOME_ROOT/$U1/.qinglab-smoke-venv" ] && [ "$kexe" = "$venv/bin/python" ]'
docker exec -d -u "$U1" "$C" python3 -m http.server "$APP_PORT" --directory /tmp >/dev/null; sleep 2
code=$(api -o /dev/null -w '%{http_code}' "$B/user/$U1/proxy/$APP_PORT/")
check "an app on port $APP_PORT opens through the hub (HTTP $code)" '[ "$code" = 200 ]'
code=$("${CURL[@]}" -o /dev/null -w '%{http_code}' "$B/user/$U1/proxy/$APP_PORT/")
check "the same app is not served without login (HTTP $code)" '[ "$code" != 200 ]'
docker exec "$C" pkill -u "$U1" -f "http.server $APP_PORT" || true

echo "== Shared folder"
# Set by the hub at start (docs/storage.md): owner = the first admin,
# group = the shared group, mode 3775 (setgid: new entries join the group;
# sticky: only an entry's creator or the folder owner can rename or delete it).
WANT="$ADMIN_UID $GID 3775"
sh_st=$(docker exec "$C" stat -c '%u %g %a' "$SHARED_DIR")
check "the shared folder is owned by $ADMIN, group $GROUP, mode 3775 (is: $sh_st)" '[ "$sh_st" = "$WANT" ]'
if [ "$sh_st" = "$WANT" ] && [ "$SHARED_LINK" = yes ]; then
    du="$SHARED_DIR/qinglab-smoke-$U1"; da="$SHARED_DIR/qinglab-smoke-$ADMIN"; f="$du/notes.txt"
    ft="$SHARED_DIR/qinglab-smoke-$U1.txt"
    cleanup_shared() {
        docker exec "$C" rm -f "$f" "$da/from-$U1" "$ft" 2>/dev/null
        docker exec "$C" rmdir "$du" "$da" "$da-renamed" 2>/dev/null
    }
    cleanup_shared
    # $U1 makes a folder and a file in ~/shared from JupyterLab (New Folder,
    # New File), so they get the umask of $U1's server.
    api -o /dev/null -X PUT -H "Content-Type: application/json" -d '{"type":"directory"}' \
        "$B/user/$U1/api/contents/shared/qinglab-smoke-$U1"
    api -o /dev/null -X PUT -H "Content-Type: application/json" \
        -d "{\"type\":\"file\",\"format\":\"text\",\"content\":\"from-$U1\\n\"}" \
        "$B/user/$U1/api/contents/shared/qinglab-smoke-$U1/notes.txt"
    docker exec -u "$ADMIN" "$C" bash -c "umask 002; mkdir $da"
    st=$(docker exec "$C" stat -c '%G %a' "$du")
    check "a folder $U1 makes in ~/shared from JupyterLab belongs to $GROUP, group-writable, setgid ($st)" '[ "$st" = "$GROUP 2775" ]'
    st=$(docker exec "$C" stat -c '%G %a' "$f")
    check "a file $U1 makes there belongs to $GROUP and is group-writable ($st)" '[ "$st" = "$GROUP 664" ]'
    check "$ADMIN can edit $U1's file in $U1's folder" 'docker exec -u "$ADMIN" "$C" bash -c "echo from-$ADMIN >> $f"'
    check "$U1 can add files in $ADMIN's folder" 'docker exec -u "$U1" "$C" bash -c "umask 002; echo x > $da/from-$U1"'
    check "$U1 cannot rename $ADMIN's top-level folder" '! docker exec -u "$U1" "$C" mv "$da" "$da-renamed" 2>/dev/null'
    docker exec "$C" rm -f "$da/from-$U1"
    check "$U1 cannot delete $ADMIN's top-level folder" '! docker exec -u "$U1" "$C" rmdir "$da" 2>/dev/null'
    docker exec "$C" rm -f "$f"
    check "$ADMIN (owner of the shared folder) can delete $U1's top-level folder" 'docker exec -u "$ADMIN" "$C" rmdir "$du"'
    # A file placed directly at the top must not be editable by others, even
    # the folder's owner (docs/user-guide.md, "Your files"; docs/storage.md,
    # host requirement 6), although its mode would allow it.
    api -o /dev/null -X PUT -H "Content-Type: application/json" \
        -d '{"type":"file","format":"text","content":"top\n"}' "$B/user/$U1/api/contents/shared/${ft##*/}"
    st=$(docker exec "$C" stat -c %a "$ft")
    check "a file $U1 places at the top of ~/shared ($st) can't be edited by $ADMIN" \
        '[ "$st" = 664 ] && ! docker exec -u "$ADMIN" "$C" bash -c "echo x >> $ft" 2>/dev/null'
    cleanup_shared
else
    skip "shared-folder behaviour: needs the shared folder set as above, and $U1's ~/shared link"
fi

echo "== Certificate reload (proxy restart) keeps sessions"
# Stops the proxy through its pid file, as the certbot deploy hook does
# (scripts/install-cert-hooks.sh).
before_user=$(docker exec "$C" pgrep -u "$U1" -f jupyterhub-singleuser | head -1)
before_proxy=$(docker exec "$C" cat "$PROXY_PID_FILE")
docker exec "$C" pkill -F "$PROXY_PID_FILE"; sleep 12
after_proxy=$(docker exec "$C" cat "$PROXY_PID_FILE")
after_user=$(docker exec "$C" pgrep -u "$U1" -f jupyterhub-singleuser | head -1)
check "the hub restarted the proxy (pid $before_proxy -> $after_proxy)" '[ -n "$after_proxy" ] && [ "$after_proxy" != "$before_proxy" ]'
check "$U1's server kept running (pid $before_user -> $after_user)" '[ -n "$before_user" ] && [ "$before_user" = "$after_user" ]'
code=$(api -o /dev/null -w '%{http_code}' "$B/user/$U1/api/status")
check "routes were restored (HTTP $code)" '[ "$code" = 200 ]'

echo "== Hub state, admin rights and the shared folder across a recreate"
# Change the top of the shared folder by hand, and make $U1 an admin through
# the hub's API. Then recreate the container, as every users.txt change does:
# the hub's state is on the host, and the hub sets both back as configured.
docker exec "$C" chmod 0775 "$SHARED_DIR"
api -o /dev/null -X PATCH -H "Content-Type: application/json" -d '{"admin": true}' "$B/hub/api/users/$U1"
a=$(api "$B/hub/api/users/$U1" | json 'd["admin"]')
check "(setup) $U1 was made an admin through the API ($a)" '[ "$a" = True ]'
docker compose --env-file "$ENV_FILE" up -d --force-recreate >/dev/null 2>&1
C=$(docker compose --env-file "$ENV_FILE" ps -q hub)
for i in $(seq 1 30); do [ "$("${CURL[@]}" -o /dev/null -w '%{http_code}' "$B/hub/health")" = 200 ] && break; sleep 2; done
who=$(api "$B/hub/api/user" | json 'd["name"]')
check "the API token still works after the container is recreated ($who)" '[ "$who" = "$ADMIN" ]'
code=$("${CURL[@]}" -b "$TMP/$U1" -o /dev/null -w '%{http_code}' "$B/hub/admin")
check "$U1 is no admin after it, as users.txt says: $U1's session can't open the admin page (HTTP $code)" '[ "$code" = 403 ]'
code=$(dbonly_api)
check "the API token of the user users.txt doesn't list stopped working (HTTP $code)" '[ "$code" = 403 ]'
api -o /dev/null -X DELETE "$B/hub/api/users/$DBONLY"
st=$(docker exec "$C" stat -c '%u %g %a' "$SHARED_DIR")
check "the hub sets the top of the shared folder again at start ($st)" '[ "$st" = "$WANT" ]'

echo "== Container start checks, the database upgrade and the CAS plugin (throwaway containers)"
mkdir "$TMP/empty-home"
out=$(docker run --rm -e JHUB_SHARED_GROUP="$GROUP" -e JHUB_SHARED_GID="$GID" -v "$TMP/empty-home:$HOME_ROOT" \
    -v "$JHUB_SHARED_DIR:$SHARED_DIR:ro" -v "$JHUB_SITE_DIR:$SITE_DIR:ro" "$IMAGE" 2>&1); rc=$?
check "an unmounted home makes the container refuse to start, naming the missing marker, and creates nothing (exit $rc)" \
    '[ $rc -ne 0 ] && [[ "$out" == *"$HOME_MARKER"* ]] && [ -z "$(ls -A "$TMP/empty-home")" ]'
# Scratch home and shared folders, and a scratch users.txt with the lines
# given. The new account gets the uid of whoever runs this test, so it can
# clean up.
mkdir -p "$TMP/new/home" "$TMP/new/shared"
touch "$TMP/new/home/${HOME_MARKER##*/}" "$TMP/new/shared/${SHARED_MARKER##*/}"
NEW_UID=$(id -u); [ "$NEW_UID" -ge 1000 ] || NEW_UID=1000
NEW_ARGS=(-e JHUB_SHARED_GROUP="$GROUP" -e JHUB_SHARED_GID="$GID" -v "$TMP/new/home:$HOME_ROOT"
    -v "$TMP/new/shared:$SHARED_DIR" -v "$TMP/new/users.txt:$USERS_FILE:ro")
users_txt() { printf '%s\n' "$@" > "$TMP/new/users.txt"; }
start_with() {  # users.txt lines -> the start's output; exit code of the start
    users_txt "$@"
    docker run --rm "${NEW_ARGS[@]}" "$IMAGE" true 2>&1
}
NEW_HOME="$TMP/new/home/qinglab-smoke"
out=$(start_with "qinglab-smoke $NEW_UID admin"); rc=$?
st=$(stat -c '%u %a' "$NEW_HOME" 2>/dev/null); ln=$(readlink "$NEW_HOME/shared")
check "a new account gets a private home ($st) with the link shared -> $ln (exit $rc)" '[ $rc = 0 ] && [ "$st" = "$NEW_UID 750" ] && [ "$ln" = "$SHARED_DIR" ]'
# Its owner locks the home and removes the link, and makes a shared folder
# read-only for the group. The next start must leave all of it as it is.
chmod 700 "$NEW_HOME"; rm -f "$NEW_HOME/shared"
mkdir "$TMP/new/shared/qinglab-smoke-work"; chmod g-w "$TMP/new/shared/qinglab-smoke-work"
chgrp "$(id -g)" "$TMP/new/shared/qinglab-smoke-work"  # a group the start would change, if it changed groups
before=$(stat -c '%u %g %a' "$NEW_HOME" "$TMP/new/shared/qinglab-smoke-work")
out=$(start_with "qinglab-smoke $NEW_UID admin"); rc=$?
after=$(stat -c '%u %g %a' "$NEW_HOME" "$TMP/new/shared/qinglab-smoke-work")
check "a start leaves an existing home and the shared folder's contents as their owners set them (exit $rc)" \
    '[ $rc = 0 ] && [ "$after" = "$before" ] && [ ! -e "$NEW_HOME/shared" ] && [ ! -L "$NEW_HOME/shared" ]'
# A home that belongs to another uid than users.txt gives (a mistyped uid, a
# root-owned dataset) must stop the start, naming the home, and stay as it is
# (principle 2; docs/storage.md, host requirement 4). The admin's line keeps
# the scratch folders the tester's to clean up, whatever the start does. It
# runs in a container kept for the next check.
before=$(stat -c '%u %g %a' "$NEW_HOME")
users_txt "qinglab-smoke $((NEW_UID + 1))" "qinglab-smoke-admin $NEW_UID admin"
cid=$(docker create "${NEW_ARGS[@]}" "$IMAGE" true)
out=$(docker start -a "$cid" 2>&1); rc=$?
check "a home owned by another uid than users.txt gives is refused, naming the home, and left as it is (exit $rc)" \
    '[ $rc -ne 0 ] && [[ "$out" == *"$HOME_ROOT/qinglab-smoke "* ]] && [ "$(stat -c "%u %g %a" "$NEW_HOME")" = "$before" ]'
# A refused start must leave nothing behind that breaks the same container's
# next start once users.txt is corrected as the refusal says (docs/users.md,
# "Apply a change"; start.py: refuse, then create). Docker restarts the same
# container, with its own /etc/group.
users_txt "qinglab-smoke $NEW_UID admin"
out=$(docker start -a "$cid" 2>&1); rc=$?
docker rm "$cid" >/dev/null
check "after users.txt is corrected as that refusal says, the same container starts on its next restart (exit $rc)" '[ $rc = 0 ]'
# A uid on a retired line would hand its files to the new account, and the
# shared group's number would open them to the group: both are refused.
for row in "$GID the shared group's number" "$NEW_UID a uid used twice"; do
    read -r old_uid what <<<"$row"
    out=$(start_with "qinglab-smoke $NEW_UID admin" "qinglab-smoke-old $old_uid retired"); rc=$?
    check "$what on a retired line is refused, naming the line (exit $rc)" '[ $rc -ne 0 ] && [[ "$out" == *qinglab-smoke-old* ]]'
done
# An update to a JupyterHub with a new database schema must not leave the hub
# unable to start: at its first start it upgrades the database and keeps a
# copy as it was (docs/operations.md, "Update the software", step 4). A
# database one schema version back, as the previous JupyterHub left it, goes
# through the call the hub makes at its start.
db_out=$(docker run --rm --network none --entrypoint /opt/jupyterhub/venv/bin/python "$IMAGE" -I -c '
import glob, logging, os, tempfile
import alembic.command, alembic.config
from sqlalchemy import create_engine
from jupyterhub import dbutil, orm
folder = tempfile.mkdtemp()
db = os.path.join(folder, "jupyterhub.sqlite"); url = "sqlite:///" + db
orm.new_session_factory(url)  # a database at the current schema
ini = os.path.join(folder, "alembic.ini"); dbutil.write_alembic_ini(ini, url)
alembic.command.downgrade(alembic.config.Config(ini), "-1")  # as the previous JupyterHub left it
dbutil.upgrade_if_needed(url, log=logging.getLogger())  # what the hub does at its start
orm.check_db_revision(create_engine(url))  # raises unless the database is at the current schema
copies = len(glob.glob(db + ".*"))
print(f"upgraded, {copies} copy")
' 2>&1 | tail -1)
check "a database the previous JupyterHub left is upgraded as at the hub's start, keeping one copy as it was ($db_out)" '[ "$db_out" = "upgraded, 1 copy" ]'
# Through CAS, a valid ticket logs in the user the CAS server names, and a
# forged ticket nobody: the plugin against a stand-in CAS 3.0 server.
cas_out=$(docker run --rm --network none --entrypoint /opt/jupyterhub/venv/bin/python "$IMAGE" -I -c '
import asyncio, threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlparse
from qinglab_jhub.cas import CASAuthenticator
SERVICE = "https://hub.example.edu:8887/hub/login"
class StandIn(BaseHTTPRequestHandler):  # answers like a CAS 3.0 server
    def do_GET(self):
        url = urlparse(self.path); query = {k: v[0] for k, v in parse_qs(url.query).items()}
        ticket = query.get("ticket", "")
        if url.path == "/cas/p3/serviceValidate" and ticket.startswith("ST-ok-") and query.get("service") == SERVICE:
            answer = f"<cas:authenticationSuccess><cas:user>{ticket[6:]}</cas:user></cas:authenticationSuccess>"
        else:
            answer = "<cas:authenticationFailure code=\"INVALID_TICKET\">invalid</cas:authenticationFailure>"
        self.send_response(200); self.end_headers()
        self.wfile.write(("<cas:serviceResponse xmlns:cas=\"http://www.yale.edu/tp/cas\">" + answer + "</cas:serviceResponse>").encode())
    def log_message(self, *args): pass
server = HTTPServer(("127.0.0.1", 0), StandIn)
threading.Thread(target=server.serve_forever, daemon=True).start()
cas = CASAuthenticator(server_url=f"http://127.0.0.1:{server.server_port}/cas/", service_url=SERVICE)
print(*[asyncio.run(cas.authenticate(None, {"ticket": t})) for t in ("ST-ok-qinglab-smoke", "ST-forged")])
' 2>&1)
check "through CAS, a valid ticket logs in the user the CAS server names, a forged one nobody ($cas_out)" '[ "$cas_out" = "qinglab-smoke None" ]'

echo "== Cleanup"
docker exec -u "$U1" "$C" bash -lc 'rm -rf ~/.qinglab-smoke-venv ~/qinglab-smoke-marimo ~/.local/share/jupyter/kernels/qinglab-smoke ~/.local/share/jupyter/kernels/qinglab-smoke-conda ~/.jupyter-envs/qinglab-smoke; rmdir ~/.jupyter-envs 2>/dev/null; conda env remove -q -y -n qinglab-smoke-conda >/dev/null; conda env remove -q -y -n qinglab-smoke-mamba >/dev/null'
[ -n "$TOKEN_ID" ] && api -o /dev/null -X DELETE "$B/hub/api/users/$ADMIN/tokens/$TOKEN_ID"
echo "removed the test venv, conda and mamba environments, kernels, marimo notebook, named server environment and API token"
echo
if [ "$FAILS" = 0 ]; then echo "ALL CHECKS PASSED"; else echo "$FAILS CHECK(S) FAILED"; exit 1; fi

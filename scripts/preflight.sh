#!/bin/bash
# Checks what the hub cannot check itself before it starts: settings file
# privacy, test-instance exposure, the public address, the certificate, the
# port and the GPU. The hub checks mounts, users.txt and login settings at
# start and refuses to start on errors. Changes nothing.
# Run from anywhere:  scripts/preflight.sh [env-file]     (default: .env)
# Use sudo if the site folder or the certificate is readable only by root.
set -uo pipefail
cd "$(dirname "$0")/.."
ENV_FILE="${1:-.env}"

fail=0
ok()   { echo "  ok    $*"; }
bad()  { echo "  FAIL  $*"; fail=1; }
warn() { echo "  warn  $*"; }

echo "Settings ($ENV_FILE)"
if [ ! -f "$ENV_FILE" ]; then
    echo "  FAIL  $ENV_FILE is missing: cp .env.example .env && chmod 600 .env"
    exit 1
fi
perm=$(stat -c %a "$ENV_FILE")
case "$perm" in 600|400) ok "$ENV_FILE is private ($perm)" ;; *) warn "$ENV_FILE is mode $perm; it can hold a secret, so: chmod 600 $ENV_FILE" ;; esac
set -a; . "./$ENV_FILE"; set +a
files="${COMPOSE_FILE:-compose.yaml}"

echo "Login (JHUB_AUTH=${JHUB_AUTH:-oidc})"
case "${JHUB_AUTH:-oidc}" in
    test)
        [ "${JHUB_BIND_IP:-0.0.0.0}" = "127.0.0.1" ] && ok "test instance bound to 127.0.0.1 only" \
            || bad "test login on JHUB_BIND_IP=${JHUB_BIND_IP:-0.0.0.0}: bind a test instance to 127.0.0.1"
        [ -z "${JHUB_PUBLIC_URL:-}" ] || warn "JHUB_PUBLIC_URL is set; a browser coming through a tunnel will be redirected to it"
        ;;
    oidc|cas)
        want="https://${JHUB_HOSTNAME:-}:${JHUB_PORT}/"
        [ "${JHUB_PUBLIC_URL:-}" = "$want" ] && ok "JHUB_PUBLIC_URL=$want" \
            || bad "JHUB_PUBLIC_URL must be $want (host name and published port)"
        if [ "${JHUB_AUTH:-oidc}" = oidc ]; then
            ok "register this callback with the login provider: ${want}hub/oauth_callback"
        else
            ok "CAS sends users back to ${CAS_SERVICE_URL:-${want}hub/login}; the CAS server must accept it"
        fi
        case ":$files:" in *:compose.tls.yaml:*) ok "compose.tls.yaml is enabled" ;; *) bad "add compose.tls.yaml to COMPOSE_FILE for HTTPS" ;; esac
        ;;
    *) bad "JHUB_AUTH must be oidc, cas or test" ;;
esac

echo "TLS"
if [ -z "${TLS_CERT_NAME:-}" ]; then
    warn "no certificate: plain HTTP (acceptable only for a 127.0.0.1 test instance)"
else
    live="${LETSENCRYPT_DIR:-/etc/letsencrypt}/live/$TLS_CERT_NAME"
    if [ -e "$live/fullchain.pem" ]; then
        ok "certificate $TLS_CERT_NAME found"
        end=$(openssl x509 -noout -enddate -in "$live/fullchain.pem" 2>/dev/null | cut -d= -f2)
        [ -n "$end" ] && ok "certificate valid until $end"
        if openssl x509 -noout -checkhost "${JHUB_HOSTNAME:-}" -in "$live/fullchain.pem" 2>/dev/null | grep -q "does match"; then
            ok "certificate covers ${JHUB_HOSTNAME:-}"
        else
            bad "certificate does not cover JHUB_HOSTNAME=${JHUB_HOSTNAME:-}"
        fi
    else
        bad "no certificate at $live (or it needs sudo to see)"
    fi
fi

echo "Docker"
docker compose --env-file "$ENV_FILE" config --quiet >/dev/null 2>&1 && ok "compose files and $ENV_FILE parse" \
    || bad "docker compose --env-file $ENV_FILE config failed"
running=$(docker ps --filter "name=^${JHUB_CONTAINER:-qinglab-jhub}$" -q)
if ss -ltnH "sport = :$JHUB_PORT" 2>/dev/null | grep -q . && [ -z "$running" ]; then
    bad "port $JHUB_PORT is already in use by something else"
else
    ok "port $JHUB_PORT is available"
fi
case ":$files:" in
    *:compose.gpu.yaml:*)
        nvidia-smi -L >/dev/null 2>&1 && ok "GPU visible on the host" || bad "compose.gpu.yaml is enabled but nvidia-smi fails" ;;
    *) warn "compose.gpu.yaml not enabled: no GPU in the container" ;;
esac

echo
[ "$fail" = 0 ] && echo "All required checks passed." || { echo "Fix the FAIL lines before starting the hub."; exit 1; }

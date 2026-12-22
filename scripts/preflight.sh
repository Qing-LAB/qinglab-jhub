#!/bin/bash
# Checks what the hub cannot check itself, before it starts: settings file
# privacy, test-instance exposure, the certificate (present, not expired,
# covering the host name), the port and the GPU. The hub checks users.txt, the
# mounts and the login settings when it starts, and refuses to start on
# errors. Changes nothing.
#   sudo scripts/preflight.sh [env-file]     (default: .env)
# sudo lets it read the certificate, which certbot keeps readable by root only.
set -uo pipefail
cd "$(dirname "$0")/.."
ENV_FILE="${1:-.env}"

fail=0
ok()   { echo "  ok    $*"; }
bad()  { echo "  FAIL  $*"; fail=1; }
warn() { echo "  warn  $*"; }

echo "Settings ($ENV_FILE)"
settings=$(scripts/settings.py "$ENV_FILE") || { echo "  FAIL  Compose cannot read the settings (above; docs/setup.md)"; exit 1; }
eval "$settings"
perm=$(stat -c %a "$ENV_FILE")
case "$perm" in 600|400) ok "$ENV_FILE is private ($perm)" ;; *) warn "$ENV_FILE is mode $perm; it can hold a secret, so: chmod 600 $ENV_FILE" ;; esac
ok "Compose reads the settings: login $JHUB_AUTH on $JHUB_BIND_IP:$JHUB_PORT"
if [ "$JHUB_AUTH" = test ] && [ "$JHUB_BIND_IP" != 127.0.0.1 ]; then
    bad "test login on $JHUB_BIND_IP: set JHUB_BIND_IP=127.0.0.1 in $ENV_FILE (docs/setup.md, section 7)"
fi

echo "Certificate"
if [ -z "$TLS_CERT_NAME" ]; then
    warn "no certificate: plain HTTP"
elif [ -z "$LETSENCRYPT_DIR" ]; then
    bad "TLS_CERT_NAME is set, but compose.tls.yaml is not in COMPOSE_FILE: add it in $ENV_FILE (docs/setup.md, section 4)"
else
    live="$LETSENCRYPT_DIR/live/$TLS_CERT_NAME"
    if [ -e "$live/fullchain.pem" ]; then
        end=$(openssl x509 -noout -enddate -in "$live/fullchain.pem" 2>/dev/null | cut -d= -f2)
        if openssl x509 -noout -checkend 0 -in "$live/fullchain.pem" >/dev/null 2>&1; then
            ok "certificate $TLS_CERT_NAME valid until $end"
        else
            bad "certificate $TLS_CERT_NAME expired on $end: renew it (docs/setup.md, section 4)"
        fi
        if openssl x509 -noout -checkhost "$JHUB_HOST" -in "$live/fullchain.pem" 2>/dev/null | grep -q "does match"; then
            ok "certificate covers $JHUB_HOST"
        else
            bad "certificate $TLS_CERT_NAME does not cover $JHUB_HOST: correct TLS_CERT_NAME or JHUB_HOSTNAME in $ENV_FILE (docs/setup.md, section 4)"
        fi
    else
        bad "no certificate at $live: check TLS_CERT_NAME, or run with sudo (docs/setup.md, section 4)"
    fi
fi

echo "Docker"
running=$(docker compose --env-file "$ENV_FILE" ps -q hub 2>/dev/null)
if ss -ltnH "sport = :$JHUB_PORT" 2>/dev/null | grep -q . && [ -z "$running" ]; then
    bad "port $JHUB_PORT is already in use by something else: stop it, or set another JHUB_PORT in $ENV_FILE (docs/setup.md, section 1)"
else
    ok "port $JHUB_PORT is available"
fi
if [ -n "$JHUB_GPU" ]; then
    nvidia-smi -L >/dev/null 2>&1 && ok "GPU visible on the host" || bad "compose.gpu.yaml is enabled but nvidia-smi fails: fix the host's NVIDIA driver, or leave compose.gpu.yaml out of COMPOSE_FILE (docs/setup.md, section 1)"
else
    warn "compose.gpu.yaml not enabled: no GPU in the container"
fi

echo
[ "$fail" = 0 ] && echo "All required checks passed." || { echo "Fix the FAIL lines before starting the hub."; exit 1; }

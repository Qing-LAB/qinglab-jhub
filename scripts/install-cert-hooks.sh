#!/bin/bash
# Installs certbot renewal hooks for qinglab-jhub. Run once, with sudo, from
# the repository folder:  sudo scripts/install-cert-hooks.sh
#
# deploy hook: after a successful renewal, stop the hub's proxy.
#   JupyterHub restarts it within seconds, and the new proxy reads the renewed
#   certificate. User sessions and running jobs are not touched.
# pre and post hooks (only if PORT80_CONTAINER is set in .env): pause the
#   container that holds port 80 while certbot's standalone check runs.
#
# certbot runs these hooks only when a certificate is actually due, and only
# if the files are executable.
set -euo pipefail
cd "$(dirname "$0")/.."

[ "$(id -u)" = 0 ] || { echo "Run with sudo." >&2; exit 1; }
[ -f .env ] || { echo ".env is missing (cp .env.example .env)." >&2; exit 1; }
set -a; . ./.env; set +a

HOOKS="${LETSENCRYPT_DIR:-/etc/letsencrypt}/renewal-hooks"
CONTAINER="${JHUB_CONTAINER:-qinglab-jhub}"
install -d "$HOOKS/deploy" "$HOOKS/pre" "$HOOKS/post"

cat > "$HOOKS/deploy/50-qinglab-jhub-reload" <<EOF
#!/bin/sh
# Installed by qinglab-jhub/scripts/install-cert-hooks.sh
docker exec "$CONTAINER" pkill -f configurable-http-proxy || true
EOF
chmod 755 "$HOOKS/deploy/50-qinglab-jhub-reload"
echo "installed $HOOKS/deploy/50-qinglab-jhub-reload"

if [ -n "${PORT80_CONTAINER:-}" ]; then
    cat > "$HOOKS/pre/10-qinglab-jhub-free-port-80" <<EOF
#!/bin/sh
# Installed by qinglab-jhub/scripts/install-cert-hooks.sh
docker stop "$PORT80_CONTAINER"
EOF
    cat > "$HOOKS/post/10-qinglab-jhub-restore-port-80" <<EOF
#!/bin/sh
# Installed by qinglab-jhub/scripts/install-cert-hooks.sh
docker start "$PORT80_CONTAINER"
EOF
    chmod 755 "$HOOKS/pre/10-qinglab-jhub-free-port-80" "$HOOKS/post/10-qinglab-jhub-restore-port-80"
    echo "installed pre/post hooks that pause $PORT80_CONTAINER during renewal"
fi

echo
echo "Test the renewal now (uses the staging server, runs pre and post hooks):"
echo "  sudo certbot renew --dry-run"

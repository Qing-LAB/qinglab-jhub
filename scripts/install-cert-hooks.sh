#!/bin/bash
# Installs the certbot deploy hook for qinglab-jhub. Run once, with sudo, from
# the repository folder:  sudo scripts/install-cert-hooks.sh
#
# After each successful renewal, the hook stops the hub's proxy through its
# pid file. JupyterHub restarts the proxy within seconds, and the new proxy
# reads the renewed certificate. User sessions and running jobs continue.
# certbot runs deploy hooks only after a certificate was actually renewed.
set -euo pipefail
cd "$(dirname "$0")/.."

[ "$(id -u)" = 0 ] || { echo "Run with sudo." >&2; exit 1; }
[ -f .env ] || { echo ".env is missing (cp .env.example .env)." >&2; exit 1; }
eval "$(scripts/settings.py .env)"
[ -n "$LETSENCRYPT_DIR" ] || { echo "compose.tls.yaml is not in COMPOSE_FILE in .env." >&2; exit 1; }

hook="$LETSENCRYPT_DIR/renewal-hooks/deploy/50-qinglab-jhub-reload"
install -d "$(dirname "$hook")"
cat > "$hook" <<EOF
#!/bin/sh
# Installed by qinglab-jhub/scripts/install-cert-hooks.sh
cd $(printf %q "$PWD") && docker compose exec -T hub pkill -F /run/jupyterhub-proxy.pid || true
EOF
chmod 755 "$hook"
echo "installed $hook"
echo
echo "Test the renewal now (uses the staging server):"
echo "  sudo certbot renew --dry-run"

#!/bin/bash
# Installs the certbot deploy hook for qinglab-jhub. Run once, with sudo, from
# the repository folder:  sudo scripts/install-cert-hooks.sh
#
# After each successful renewal, the hook stops the hub's proxy through its
# pid file. JupyterHub restarts the proxy within seconds, and the new proxy
# reads the renewed certificate. User sessions and running jobs continue.
# certbot runs deploy hooks only after a certificate was actually renewed. If
# the hook fails (for example the hub isn't running), certbot reports it; the
# renewal itself is kept, and the hub reads the new certificate at its next
# start.
set -euo pipefail
cd "$(dirname "$0")/.."

[ "$(id -u)" = 0 ] || { echo "Run with sudo." >&2; exit 1; }
[ -f .env ] || { echo ".env is missing (cp .env.example .env)." >&2; exit 1; }
settings=$(scripts/settings.py .env) || exit 1
eval "$settings"
[ -n "$LETSENCRYPT_DIR" ] || { echo "compose.tls.yaml is not in COMPOSE_FILE in .env." >&2; exit 1; }

case "$PWD" in *"'"*) echo "The repository's path contains a quote ('); move the repository." >&2; exit 1 ;; esac
hook="$LETSENCRYPT_DIR/renewal-hooks/deploy/50-qinglab-jhub-reload"
install -d "$(dirname "$hook")"
cat > "$hook" <<EOF
#!/bin/sh
# Installed by qinglab-jhub/scripts/install-cert-hooks.sh. Run it again if the
# repository moves.
cd '$PWD' && exec docker compose exec -T hub pkill -F '$PROXY_PID_FILE'
EOF
chmod 755 "$hook"
echo "installed $hook"
echo
echo "Test the renewal now (uses the staging server):"
echo "  sudo certbot renew --dry-run"

#!/bin/bash
# Starts one user's Jupyter server (JupyterHub runs this as that user).
#
# The server's name, set by the user in the Hub Control Panel (JupyterHub's
# named servers), chooses its environment:
#   default server       the image's basic environment, always available
#   server named <name>  ~/.jupyter-envs/<name>, the user's own environment;
#                        its first start copies the basic one there
# Users add what they like to their own environments; see docs/user-guide.md.
#
# umask 002: new files and folders are group-writable, so members of the
# shared group can edit each other's work in shared folders.
umask 002

BASIC_ENV=/opt/jupyterhub/venv
NAME="${JUPYTERHUB_SERVER_NAME:-}"

if [ -z "$NAME" ]; then
    ENV=$BASIC_ENV
else
    case "$NAME" in .*|*/*) echo "qinglab-jhub: unusable server name '$NAME'" >&2; exit 1 ;; esac
    ENV="$HOME/.jupyter-envs/$NAME"
    if [ ! -e "$ENV" ]; then
        mkdir -p "$HOME/.jupyter-envs" && cp -R "$BASIC_ENV" "$ENV" \
            && echo "qinglab-jhub: created $ENV from the basic environment" >&2
    fi
fi

# The environment's tools (jupyter, marimo) come last on PATH. Users' own
# venvs, once activated, come first.
export PATH="$PATH:$ENV/bin"
exec "$ENV/bin/jupyterhub-singleuser" "$@"

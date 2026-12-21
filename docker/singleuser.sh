#!/bin/bash
# Starts one user's Jupyter server (JupyterHub runs this as that user).
#
# umask 002: new files and folders are group-writable, so members of the
# shared group can edit each other's work in shared folders.
umask 002

# The hub's tools (jupyter, marimo) come last on PATH. Users' own venvs,
# once activated, come first.
export PATH="$PATH:/opt/jupyterhub/venv/bin"

exec /opt/jupyterhub/venv/bin/jupyterhub-singleuser "$@"

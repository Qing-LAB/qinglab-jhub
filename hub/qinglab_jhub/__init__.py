"""qinglab-jhub's extensions to JupyterHub.

- accounts  users.txt, the list of accounts. The only code that reads it;
            used by start and by jupyterhub_config.py.
- start     the container's entry point (Docker ENTRYPOINT): prepares the
            container (its docstring lists what it checks and sets), then
            runs the command given (Docker CMD: JupyterHub).
- spawner   UserEnvSpawner, spawner "user-env": each user server runs from
            the Python environment its name chooses.
- cas       CASAuthenticator, authenticator "cas": login through a CAS server.
"""

# Paths inside the container. compose.yaml mounts the host folders here, and
# scripts/settings.py reads these names to find them in Compose's settings and
# hands them to the other scripts. docker/Dockerfile spells SHARED_DIR again
# for the link /etc/skel/shared, because it can't import it.
SITE_DIR = "/srv/jhub"  # JHUB_SITE_DIR: users.txt and the hub's state
USERS_FILE = f"{SITE_DIR}/users.txt"
STATE_DIR = f"{SITE_DIR}/state"
HOME_ROOT = "/home"  # JHUB_HOME_DIR
SHARED_DIR = "/mnt/shared"  # JHUB_SHARED_DIR
CERT_DIR = "/etc/letsencrypt"  # LETSENCRYPT_DIR, read-only (compose.tls.yaml)
# Marker files that prove the host folders are mounted (docs/storage.md).
HOME_MARKER = f"{HOME_ROOT}/.qinglab-jhub-home"
SHARED_MARKER = f"{SHARED_DIR}/.qinglab-jhub-shared"
# The proxy's pid file. After a certificate renewal, the certbot hook stops
# the proxy through it, and JupyterHub restarts it with the new certificate.
PROXY_PID_FILE = "/run/jupyterhub-proxy.pid"

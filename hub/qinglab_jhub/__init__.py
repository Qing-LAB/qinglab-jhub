"""qinglab-jhub's extensions to JupyterHub.

Each module plugs into a standard extension point and is configured in
jupyterhub_config.py like JupyterHub's own classes:

- accounts  users.txt, the list of accounts. The only code that reads it.
- start     the container's entry point (Docker ENTRYPOINT): checks the
            mounts, creates the accounts, sets the top of the shared folder,
            then runs the command given (Docker CMD: JupyterHub).
- spawner   UserEnvSpawner, spawner "user-env": each user server runs from
            the Python environment its name chooses.
- cas       CASAuthenticator, authenticator "cas": login through a CAS server.
"""

# Paths inside the container. compose.yaml mounts the host folders here.
SITE_DIR = "/srv/jhub"  # JHUB_SITE_DIR: users.txt and the hub's state
USERS_FILE = f"{SITE_DIR}/users.txt"
STATE_DIR = f"{SITE_DIR}/state"
HOME_ROOT = "/home"  # JHUB_HOME_DIR
SHARED_DIR = "/mnt/shared"  # JHUB_SHARED_DIR
# Marker files that prove the host folders are mounted (docs/storage.md).
HOME_MARKER = f"{HOME_ROOT}/.qinglab-jhub-home"
SHARED_MARKER = f"{SHARED_DIR}/.qinglab-jhub-shared"

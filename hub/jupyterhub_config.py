"""JupyterHub configuration for qinglab-jhub.

Settings only: values, values derived from them (such as the logins' return
addresses), and checks that refuse a bad combination. Code lives in the
qinglab_jhub package next to this file, as JupyterHub plugins selected by
name below. Nothing site-specific is written here: it comes from users.txt,
and from .env through the environment that compose.yaml sets.
"""

import os

from qinglab_jhub import CERT_DIR, PROXY_PID_FILE, STATE_DIR, USERS_FILE, accounts

c = get_config()  # noqa: F821


def env(name):
    value = os.environ.get(name, "")
    if not value:
        raise SystemExit(f"qinglab-jhub: {name} is not set (see .env.example)")
    return value


# --- Accounts: users.txt decides, at every start ----------------------------
users = accounts.load(USERS_FILE)
active = [user.name for user in users if not user.retired]
admins = [user.name for user in users if user.admin]
c.Authenticator.allowed_users = set(active)
# Retired accounts can't log in, and JupyterHub revokes their roles and tokens.
c.Authenticator.blocked_users = {user.name for user in users if user.retired}
# Only users.txt lets people in, not the hub's database of everyone who has
# logged in before. (JupyterHub's default would also let those in.)
c.Authenticator.allow_existing_users = False
# Roles decide what each login cookie and API token may do. Both lists are
# exact: at every start JupyterHub grants and revokes to match them, so
# someone whose line was deleted keeps no access, even with an old session.
c.JupyterHub.load_roles = [
    {"name": "user", "users": active},
    {"name": "admin", "users": admins},
]

# --- Address and TLS ----------------------------------------------------------
# The address users type. JupyterHub uses it for redirects and absolute links,
# and the logins derive their return addresses from it. compose.yaml builds it
# from JHUB_HOSTNAME and JHUB_PORT; a test instance reached through an SSH
# tunnel leaves it empty.
public_url = os.environ.get("JHUB_PUBLIC_URL", "")
if public_url:
    public_url = public_url.rstrip("/") + "/"
    c.JupyterHub.public_url = public_url

cert_name = os.environ.get("TLS_CERT_NAME", "")
if cert_name:
    # Read straight from the host's /etc/letsencrypt (mounted read-only by
    # compose.tls.yaml).
    live = f"{CERT_DIR}/live/{cert_name}"
    for name in ("fullchain.pem", "privkey.pem"):
        if not os.path.exists(f"{live}/{name}"):
            raise SystemExit(
                f"qinglab-jhub: {live}/{name} not found. Is compose.tls.yaml in COMPOSE_FILE, "
                "and does TLS_CERT_NAME match the certificate name?"
            )
    c.JupyterHub.ssl_cert = f"{live}/fullchain.pem"
    c.JupyterHub.ssl_key = f"{live}/privkey.pem"

# After a certificate renewal, the certbot hook (scripts/install-cert-hooks.sh)
# stops the proxy through this file. JupyterHub restarts the proxy within
# seconds, with the new certificate; user servers keep running.
c.ConfigurableHTTPProxy.pid_file = PROXY_PID_FILE

# --- Login (JHUB_AUTH) ----------------------------------------------------------
# Every login is an authenticator selected by name, configured below.
auth = env("JHUB_AUTH")
if auth in ("oidc", "cas"):
    # The university's login sends users back to an https:// address.
    if not cert_name:
        raise SystemExit("qinglab-jhub: login needs HTTPS. Set TLS_CERT_NAME (see docs/setup.md).")
    if not public_url.startswith("https://"):
        raise SystemExit("qinglab-jhub: login needs JHUB_PUBLIC_URL=https://<host>:<port>/")

if auth == "oidc":
    # oauthenticator's OpenID Connect login. It reads OPENID_PROVIDER_URL,
    # OAUTH_CLIENT_ID, OAUTH_CLIENT_SECRET and OAUTH2_USERNAME_KEY from the
    # environment, the provider's addresses from its discovery document, and
    # checks the ID token's signature.
    for name in ("OPENID_PROVIDER_URL", "OAUTH_CLIENT_ID", "OAUTH_CLIENT_SECRET"):
        env(name)
    c.JupyterHub.authenticator_class = "oidc"
    c.OIDCOAuthenticator.oauth_callback_url = public_url + "hub/oauth_callback"
    c.OIDCOAuthenticator.scope = ["openid", "profile"]
    # Go straight to the university login page instead of showing a button.
    c.Authenticator.auto_login = True
elif auth == "cas":
    # The fallback: the same login server through CAS (qinglab_jhub/cas.py).
    service_url = os.environ.get("CAS_SERVICE_URL") or public_url + "hub/login"
    if not service_url.startswith(public_url):
        raise SystemExit("qinglab-jhub: CAS_SERVICE_URL must start with JHUB_PUBLIC_URL")
    c.JupyterHub.authenticator_class = "cas"
    c.CASAuthenticator.server_url = env("CAS_SERVER_URL")
    c.CASAuthenticator.service_url = service_url
elif auth == "test":
    # Test mode: shared passwords for the users listed in users.txt. Admins
    # must use the separate admin password. Never in production.
    c.JupyterHub.authenticator_class = "shared-password"
    c.SharedPasswordAuthenticator.user_password = env("JHUB_TEST_PASSWORD")
    c.SharedPasswordAuthenticator.admin_password = env("JHUB_TEST_ADMIN_PASSWORD")
    # This login needs admin_users to know who must use the admin password.
    # (JupyterHub logs a warning that the admin role is also set, and merges
    # the two lists, which are the same.)
    c.Authenticator.admin_users = set(admins)
else:
    raise SystemExit(f"qinglab-jhub: unknown JHUB_AUTH={auth!r} (use oidc, cas or test)")

# --- Hub state, kept on the host so it survives rebuilds --------------------
c.JupyterHub.db_url = f"sqlite:///{STATE_DIR}/jupyterhub.sqlite"
c.JupyterHub.cookie_secret_file = f"{STATE_DIR}/jupyterhub_cookie_secret"
c.JupyterHub.token_signing_keys_dir = f"{STATE_DIR}/token_keys"

# --- User servers -----------------------------------------------------------
# Users start servers by name in the Hub Control Panel. The default server
# runs the image's basic environment; a server named <name> runs the user's
# own environment ~/.jupyter-envs/<name> (qinglab_jhub/spawner.py).
c.JupyterHub.allow_named_servers = True
c.JupyterHub.spawner_class = "user-env"
c.Spawner.env_keep.append("TZ")
# JupyterLab's file browser is rooted at the user's home; marimo and terminals
# start there. The shared folder appears as the link ~/shared -> /mnt/shared.
# Access itself is decided by file permissions, not by these views.
c.Spawner.notebook_dir = "~"
c.Spawner.default_url = "/lab"
# A named server's first start copies the basic environment, which takes time.
c.Spawner.http_timeout = 60
c.Spawner.start_timeout = 120

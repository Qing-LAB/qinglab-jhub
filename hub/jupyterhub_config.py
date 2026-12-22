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
        raise SystemExit(
            f"qinglab-jhub: {name} is not set. Set it in the env file (docs/setup.md: section 5 for "
            "the logins, section 7 for a test instance)."
        )
    return value


# --- Accounts: users.txt decides, at every start ----------------------------
users = accounts.load(USERS_FILE)
active = [user.name for user in users if not user.retired]
admins = [user.name for user in users if user.admin]
c.Authenticator.allowed_users = set(active)
# Retired accounts can't log in, and JupyterHub revokes their roles and tokens.
c.Authenticator.blocked_users = {user.name for user in users if user.retired}
# Only users.txt lets people in, not the hub's database of everyone who has
# logged in before. (The base Authenticator, which the CAS and test logins
# use, would also let those in by default; oauthenticator already doesn't.)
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
                f"qinglab-jhub: {live}/{name} not found. Get the certificate, set TLS_CERT_NAME in the "
                "env file to its name, and list compose.tls.yaml in COMPOSE_FILE (docs/setup.md, section 4)."
            )
    c.JupyterHub.ssl_cert = f"{live}/fullchain.pem"
    c.JupyterHub.ssl_key = f"{live}/privkey.pem"

# After a certificate renewal, the certbot hook (scripts/install-cert-hooks.sh)
# stops the proxy through this file. JupyterHub restarts the proxy within
# seconds, with the new certificate; user servers keep running.
c.ConfigurableHTTPProxy.pid_file = PROXY_PID_FILE

# --- Login (JHUB_AUTH) ----------------------------------------------------------
# Every login is an authenticator selected by name, configured below.
auth = os.environ["JHUB_AUTH"]  # compose.yaml sets it
if auth in ("oidc", "cas"):
    # The university's login sends users back to an https:// address.
    if not cert_name:
        raise SystemExit(
            "qinglab-jhub: the university login needs HTTPS. Set TLS_CERT_NAME in the env file and list "
            "compose.tls.yaml in COMPOSE_FILE (docs/setup.md, section 4)."
        )
    if not public_url.startswith("https://"):
        raise SystemExit(
            f"qinglab-jhub: the university login needs an https:// address, but JHUB_PUBLIC_URL is "
            f"{public_url!r}. Remove JHUB_PUBLIC_URL from the env file, so compose.yaml builds the "
            "address from JHUB_HOSTNAME and JHUB_PORT (docs/setup.md, section 5)."
        )

if auth == "oidc":
    # oauthenticator's OpenID Connect login. It reads the provider's addresses
    # from its discovery document, and checks the ID token's signature.
    c.JupyterHub.authenticator_class = "oidc"
    c.OIDCOAuthenticator.openid_provider_url = env("OPENID_PROVIDER_URL")
    c.OIDCOAuthenticator.client_id = env("OAUTH_CLIENT_ID")
    c.OIDCOAuthenticator.client_secret = env("OAUTH_CLIENT_SECRET")
    c.OIDCOAuthenticator.username_claim = env("OAUTH2_USERNAME_KEY")
    c.OIDCOAuthenticator.oauth_callback_url = public_url + "hub/oauth_callback"
    c.OIDCOAuthenticator.scope = ["openid", "profile"]
    # Go straight to the university login page instead of showing a button.
    c.Authenticator.auto_login = True
elif auth == "cas":
    # The fallback: the same login server through CAS (qinglab_jhub/cas.py).
    service_url = os.environ.get("CAS_SERVICE_URL") or public_url + "hub/login"
    if not service_url.startswith(public_url):
        raise SystemExit(
            f"qinglab-jhub: CAS_SERVICE_URL={service_url} is not under the hub's address {public_url}. "
            "Correct it in the env file, or remove it for the default (docs/setup.md, section 5)."
        )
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
    raise SystemExit(
        f"qinglab-jhub: unknown JHUB_AUTH={auth!r} in the env file. Use oidc, cas or test "
        "(docs/setup.md, section 5)."
    )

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
# umask 002: what users create is group-writable, so members of the shared
# group can edit each other's work in shared folders.
c.LocalProcessSpawner.popen_kwargs = {"umask": 0o002}
# JupyterLab's file browser is rooted at the user's home; marimo and terminals
# start there. The shared folder appears as the link ~/shared -> /mnt/shared.
# Access itself is decided by file permissions, not by these views.
c.Spawner.notebook_dir = "~"
# A named server's first start copies the basic environment within the start.
c.Spawner.start_timeout = 120

"""JupyterHub configuration for qinglab-jhub.

Nothing site-specific is written here. It comes from environment variables
(set in .env) and from the site directory mounted at /srv/jhub.

Login (JHUB_AUTH): the university's login server authenticates users through
OpenID Connect (oidc), using JupyterHub's official oauthenticator package
(GenericOAuthenticator). The fallback, CAS (cas), is a small login on
JupyterHub's Authenticator API with the python-cas library, because no
maintained CAS login exists for JupyterHub.
"""

import os

c = get_config()  # noqa: F821

SITE_DIR = "/srv/jhub"


def env(name):
    value = os.environ.get(name, "")
    if not value:
        raise SystemExit(f"qinglab-jhub: {name} is not set (see .env.example)")
    return value


def read_users(path):
    """Return {username: is_admin} from users.txt (format: name uid [admin]).
    The entrypoint has already validated the file and created the accounts."""
    users = {}
    with open(path) as f:
        for line in f:
            fields = line.split("#", 1)[0].split()
            if fields:
                users[fields[0]] = "admin" in fields[2:]
    return users


users = read_users(os.path.join(SITE_DIR, "users.txt"))

# --- Network and TLS --------------------------------------------------------
c.JupyterHub.port = 8000
cert_name = os.environ.get("TLS_CERT_NAME", "")
if cert_name:
    # Read straight from the host's /etc/letsencrypt (mounted read-only by
    # compose.tls.yaml). After a renewal, the certbot deploy hook stops the
    # proxy; JupyterHub restarts it within seconds with the new certificate.
    live = f"/etc/letsencrypt/live/{cert_name}"
    for name in ("fullchain.pem", "privkey.pem"):
        if not os.path.exists(f"{live}/{name}"):
            raise SystemExit(
                f"qinglab-jhub: {live}/{name} not found. Is compose.tls.yaml in COMPOSE_FILE, "
                "and does TLS_CERT_NAME match the certificate name?"
            )
    c.JupyterHub.ssl_cert = f"{live}/fullchain.pem"
    c.JupyterHub.ssl_key = f"{live}/privkey.pem"

c.ConfigurableHTTPProxy.pid_file = "/tmp/jupyterhub-proxy.pid"

# The address users type, for example https://hub.example.edu:8887/. JupyterHub
# uses it for redirects and absolute links. Leave it empty for a test instance
# reached through an SSH tunnel; otherwise browsers are sent to the real host
# name, which a 127.0.0.1-only test instance doesn't answer on.
public_url = os.environ.get("JHUB_PUBLIC_URL", "")
if public_url:
    c.JupyterHub.public_url = public_url

# --- Login ------------------------------------------------------------------
# Only accounts listed in users.txt can log in; "admin" marks administrators.
c.Authenticator.allowed_users = set(users)
c.Authenticator.admin_users = {name for name, admin in users.items() if admin}

auth = os.environ.get("JHUB_AUTH", "oidc")
if auth in ("oidc", "cas"):
    # The university's login sends users back to an https:// address, so the
    # hub must serve HTTPS with a real certificate.
    if not cert_name:
        raise SystemExit("qinglab-jhub: login needs HTTPS. Set TLS_CERT_NAME (see docs/setup.md).")
    if not public_url.startswith("https://"):
        raise SystemExit("qinglab-jhub: login needs JHUB_PUBLIC_URL=https://<host>:<port>/")

if auth == "test":
    # Test mode: shared passwords for the users listed in users.txt.
    # Admins must use the separate admin password. Never in production.
    c.JupyterHub.authenticator_class = "shared-password"
    c.SharedPasswordAuthenticator.user_password = env("JHUB_TEST_PASSWORD")
    c.SharedPasswordAuthenticator.admin_password = env("JHUB_TEST_ADMIN_PASSWORD")
elif auth == "oidc":
    env("OAUTH_CLIENT_ID")
    env("OAUTH_CLIENT_SECRET")
    # oauthenticator reads the client ID and secret from OAUTH_CLIENT_ID and
    # OAUTH_CLIENT_SECRET. The callback is derived from the public address;
    # register exactly this URL with the login provider.
    c.JupyterHub.authenticator_class = "oauthenticator.generic.GenericOAuthenticator"
    c.GenericOAuthenticator.oauth_callback_url = public_url.rstrip("/") + "/hub/oauth_callback"
    c.GenericOAuthenticator.authorize_url = env("OIDC_AUTHORIZE_URL")
    c.GenericOAuthenticator.token_url = env("OIDC_TOKEN_URL")
    c.GenericOAuthenticator.userdata_url = env("OIDC_USERDATA_URL")
    c.GenericOAuthenticator.scope = env("OIDC_SCOPE").split()
    c.GenericOAuthenticator.username_claim = env("OIDC_USERNAME_CLAIM")
    c.GenericOAuthenticator.login_service = env("OIDC_LOGIN_SERVICE")
    c.GenericOAuthenticator.logout_redirect_url = os.environ.get("OIDC_LOGOUT_URL", "")
    # Go straight to the university login page instead of showing a button.
    c.Authenticator.auto_login = True
elif auth == "cas":
    # CAS 3.0 protocol. python-cas (maintained) builds the CAS addresses and
    # checks tickets; the code below only connects it to JupyterHub. As with
    # OIDC, JupyterHub's own login checks apply users.txt.
    import asyncio

    from cas import CASClient
    from jupyterhub.auth import Authenticator
    from jupyterhub.handlers import BaseHandler, LogoutHandler
    from tornado import web

    # Where CAS sends users back. It must be an address the CAS server accepts
    # for this hub. JupyterHub forwards <public URL>login to its /hub/login.
    service_url = os.environ.get("CAS_SERVICE_URL") or public_url.rstrip("/") + "/hub/login"
    if not service_url.startswith(public_url.rstrip("/") + "/"):
        raise SystemExit("qinglab-jhub: CAS_SERVICE_URL must start with JHUB_PUBLIC_URL")
    cas = CASClient(
        version=3,
        server_url=env("CAS_SERVER_URL").rstrip("/") + "/",
        service_url=service_url,
    )

    class CASLoginHandler(BaseHandler):
        async def get(self):
            ticket = self.get_argument("ticket", "")
            if not ticket:
                # To the university login; it sends the browser back to
                # service_url with a one-time ticket.
                self.redirect(cas.get_login_url())
                return
            user = await self.login_user({"ticket": ticket})
            if user is None:
                raise web.HTTPError(403, "Not a user of this hub, or the login ticket is invalid.")
            # To the hub's start page, which sends the user on as usual. (Not
            # get_next_url: it would carry the used ticket along in the URL.)
            self.redirect(self.hub.base_url)

    class CASLogoutHandler(LogoutHandler):
        async def render_logout_page(self):
            # After the hub logout, end the university login session too.
            self.redirect(cas.get_logout_url(), permanent=False)

    class CASAuthenticator(Authenticator):
        def get_handlers(self, app):
            return [("/login", CASLoginHandler), ("/logout", CASLogoutHandler)]

        async def authenticate(self, handler, data):
            # The CAS server tells who the ticket belongs to (None if invalid).
            # JupyterHub's token API can also call this, without a ticket.
            ticket = (data or {}).get("ticket")
            if not ticket:
                return None
            user, _attributes, _pgtiou = await asyncio.to_thread(cas.verify_ticket, ticket)
            return user

    c.JupyterHub.authenticator_class = CASAuthenticator
else:
    raise SystemExit(f"qinglab-jhub: unknown JHUB_AUTH={auth!r} (use oidc, cas or test)")

# --- Hub state, kept on the host so it survives rebuilds --------------------
c.JupyterHub.db_url = f"sqlite:///{SITE_DIR}/state/jupyterhub.sqlite"
c.JupyterHub.cookie_secret_file = f"{SITE_DIR}/state/jupyterhub_cookie_secret"
c.JupyterHub.token_signing_keys_dir = f"{SITE_DIR}/state/token_keys"

# --- User servers -----------------------------------------------------------
# Users start servers by name in the Hub Control Panel. The default server
# runs the image's basic environment; a server named <name> runs the user's
# own environment ~/.jupyter-envs/<name> (docker/singleuser.sh).
c.JupyterHub.allow_named_servers = True
c.Spawner.cmd = ["/usr/local/sbin/singleuser.sh"]
# JupyterLab's file browser is rooted at the user's home; marimo and terminals
# start there. The shared folder appears as the link ~/shared -> /mnt/shared.
# Access itself is decided by file permissions, not by these views.
c.Spawner.notebook_dir = "~"
c.Spawner.default_url = "/lab"
c.Spawner.http_timeout = 60
c.Spawner.start_timeout = 120

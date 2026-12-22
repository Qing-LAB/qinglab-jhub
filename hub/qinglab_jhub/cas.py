"""CASAuthenticator: login through a CAS server (CAS protocol 3.0).

JupyterHub has no maintained CAS authenticator. This one implements
JupyterHub's Authenticator API; the maintained python-cas client builds the
CAS addresses and validates the tickets. JupyterHub's own login checks
(allowed users, the admin role) apply as with any authenticator.
"""

import asyncio

import requests
from cas import CASClient
from jupyterhub.auth import Authenticator
from jupyterhub.handlers import BaseHandler, LogoutHandler
from tornado import web
from traitlets import Float, Unicode


class TimeoutSession(requests.Session):
    """A requests session whose requests time out unless told otherwise.

    python-cas sets no timeout on its requests, and requests has none by
    default, so a CAS server that doesn't answer would hold the login
    forever. python-cas takes the session to use as its session argument.
    """

    def __init__(self, timeout):
        super().__init__()
        self.timeout = timeout

    def request(self, *args, **kwargs):
        kwargs.setdefault("timeout", self.timeout)
        return super().request(*args, **kwargs)


class CASLoginHandler(BaseHandler):
    async def get(self):
        ticket = self.get_argument("ticket", "")
        if not ticket:
            # To the CAS login page. It sends the browser back to the
            # service URL with a one-time ticket.
            self.redirect(self.authenticator.cas_client.get_login_url())
            return
        user = await self.login_user({"ticket": ticket})
        if user is None:
            raise web.HTTPError(403, "Not a user of this hub, or the login ticket is invalid.")
        # To the hub's start page, which sends the user on as usual.
        # (get_next_url would carry the used ticket along in the URL.)
        self.redirect(self.hub.base_url)


class CASLogoutHandler(LogoutHandler):
    async def render_logout_page(self):
        # After the hub logout, end the CAS login session too.
        self.redirect(self.authenticator.cas_client.get_logout_url(), permanent=False)


class CASAuthenticator(Authenticator):
    server_url = Unicode(
        config=True,
        help="Base address of the CAS server, for example https://login.example.edu/cas/",
    )
    service_url = Unicode(
        config=True,
        help="""Where the CAS server sends users back after login: this hub's
        <public URL>hub/login, or another address of this hub that the CAS
        server accepts and JupyterHub forwards there, such as <public URL>login.""",
    )
    timeout = Float(
        10,
        config=True,
        help="Seconds to wait for the CAS server to check a login ticket.",
    )

    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        for name in ("server_url", "service_url"):
            if not getattr(self, name):
                raise ValueError(f"CASAuthenticator.{name} is not set")
        self.cas_client = CASClient(
            version=3,
            server_url=self.server_url.rstrip("/") + "/",
            service_url=self.service_url,
            session=TimeoutSession(self.timeout),
        )

    def get_handlers(self, app):
        return [("/login", CASLoginHandler), ("/logout", CASLogoutHandler)]

    async def authenticate(self, handler, data):
        # The CAS server tells who the ticket belongs to (None if invalid).
        # JupyterHub's token API can also call this, without a ticket.
        ticket = (data or {}).get("ticket")
        if not ticket:
            return None
        try:
            user, _attributes, _pgtiou = await asyncio.to_thread(self.cas_client.verify_ticket, ticket)
        except requests.RequestException as error:
            self.log.error("CAS ticket check failed: %s", error)
            raise web.HTTPError(503, "The login server did not answer. Try again later.") from error
        return user

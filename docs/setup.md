# Setting up a server

Commands below assume the repository folder as the working directory. To use
`.env` values in your shell, load them first:

```bash
set -a; . ./.env; set +a
```

## 1. Host prerequisites

- Docker Engine with the compose plugin.
- For a GPU: the NVIDIA driver and the NVIDIA container toolkit. `nvidia-smi`
  must work on the host. The CUDA version it shows must be at least the CUDA
  version of the image (`CUDA_IMAGE` in `docker/Dockerfile`).
- certbot on the host, with a certificate for the hub's host name (section 4).
- Network: the hub's port reachable by users. Ports that Docker publishes
  bypass `ufw`, so a `ufw` rule neither opens nor closes them. Restrict
  access with `JHUB_BIND_IP` or an upstream firewall if needed.

## 2. Storage

Read [storage.md](storage.md). Then create the folders and markers:

```bash
sudo install -d -m 755 "$JHUB_HOME_DIR" "$JHUB_SHARED_DIR" "$JHUB_SITE_DIR"
sudo touch "$JHUB_HOME_DIR/.qinglab-jhub-home" "$JHUB_SHARED_DIR/.qinglab-jhub-shared"
```

## 3. Accounts

```bash
sudo cp examples/users.example.txt "$JHUB_SITE_DIR/users.txt"
sudo nano "$JHUB_SITE_DIR/users.txt"
```

Use exactly the login name the university login returns. For someone who already has a home, use the uid that owns it
(`stat -c %u <home>`). Never give a retired uid to someone new. Details and
examples: [users.md](users.md).

## 4. Certificate (required for login)

Users log in on the university's page, which then sends them back to the hub
at an `https://` address. So the hub must serve HTTPS with a certificate that
browsers trust and that covers `JHUB_HOSTNAME`.

- **Get it** with certbot on the host, by any method that works for this
  server. The hub reads `$LETSENCRYPT_DIR/live/$TLS_CERT_NAME/` through
  `compose.tls.yaml`, mounted read-only. The private key is never copied
  anywhere.
- **Keep it renewed.** Install the hooks once:
  ```bash
  sudo scripts/install-cert-hooks.sh
  sudo certbot renew --dry-run
  ```
  - After each successful renewal, the deploy hook restarts only the hub's
    proxy, which picks up the new certificate. User sessions and running
    jobs are not affected.
  - If another container holds port 80, which certbot's standalone method
    needs, set `PORT80_CONTAINER` in `.env` before running the script. That
    container is then paused for about a minute during each renewal.
- **Check it** any time: `scripts/preflight.sh` shows whether the certificate
  exists, its expiry date, and whether it covers `JHUB_HOSTNAME`.

## 5. University login (one-time registration)

The university's login server authenticates users: its usual page, its
accounts, its MFA. The hub never sees passwords. It receives the login name,
then checks `users.txt`. The hub talks to the login server through OIDC,
using JupyterHub's official `oauthenticator`. Many university login servers
that use CAS offer OIDC on the same server.

The hub has to be registered once with the university's SSO team. Ask for:

| Item | Value |
|---|---|
| Client type | Confidential client, authorization code flow |
| Redirect (callback) URI | `<JHUB_PUBLIC_URL>hub/oauth_callback`, for example `https://hub.example.edu:8887/hub/oauth_callback`, plus one on a test port if you want to test in parallel |
| Scopes | `openid profile` |
| Username | Which field carries the login name |

Put the client ID and secret they issue in `.env` (`OAUTH_CLIENT_ID`,
`OAUTH_CLIENT_SECRET`), and keep `.env` at mode 600. Set the three endpoint
URLs to the provider that issued the client, from its discovery document
(`<issuer>/.well-known/openid-configuration`). Any standard OIDC provider
works; only these values change.

To see which field carries the login name, probe it on the test instance
before going live:

1. Set `OIDC_USERNAME_CLAIM=show-all-fields`, a field that doesn't exist, and
   start the test instance.
2. Log in once. The login fails on purpose, and the hub log lists every
   field the provider sent:
   `docker compose --env-file .env.test logs hub | grep "No show-all-fields found"`
3. Pick the field whose value is exactly the login name (such as `jdoe12`),
   set `OIDC_USERNAME_CLAIM` to it, and run
   `docker compose --env-file .env.test up -d`.
4. Log in again. The log should show `User logged in: <login name>`.

The same first login also shows whether users land directly on the
university's login page, or on a page with other sign-in buttons first.

### CAS fallback

If the OIDC registration isn't available, the hub can use the same login
server through CAS instead. It is off unless chosen. In `.env` set
`JHUB_AUTH=cas` and `CAS_SERVER_URL` (for example
`https://login.example.edu/cas/`), then run `docker compose up -d`. To go back,
set `JHUB_AUTH=oidc` and run `docker compose up -d` again. No rebuild is
needed either way.

- CAS needs no client ID or secret. The CAS server only has to accept the
  hub's return address: `CAS_SERVICE_URL`, by default
  `<JHUB_PUBLIC_URL>hub/login`. If an earlier service on the same host and
  port was accepted at `<JHUB_PUBLIC_URL>login`, set that; JupyterHub forwards
  it to `/hub/login`.
- The login name is the CAS user name. `users.txt` applies exactly as with
  OIDC: names not listed are refused.
- Logging out of the hub also ends the university login session.
- Check the redirect without logging in:
  `curl -sk -o /dev/null -w '%{redirect_url}\n' <JHUB_PUBLIC_URL>hub/login`
  should print the CAS server's `login?service=` address with the return
  address in it. One real login confirms the rest.

JupyterHub has no maintained CAS login package, so this one is about 40 lines
in `hub/jupyterhub_config.py`: JupyterHub's documented Authenticator API plus
the maintained `python-cas` library, which builds the CAS addresses and checks
the login tickets (CAS protocol 3.0).

## 6. Shared folder

The hub sets the top of the shared folder at every start, and nothing inside
it: owner = the first account marked `admin` in `users.txt`, group = the
shared group (`JHUB_SHARED_GROUP`), mode `3775`. There is nothing to run by
hand; to hand the folder to another admin, change `users.txt` and restart.

- Everyone can create folders at the top of the shared folder.
- New folders and files belong to the shared group and are group-writable
  (setgid bit, plus umask 002 in user servers), so everyone can work in them.
- Only the person who created a top-level folder, or the admin, can rename
  or delete it (sticky bit). Inside a folder, members can edit and delete
  each other's files; that is what sharing means.
- Work in folders. A file placed directly at the top can be edited only by
  its owner, because the kernel's `fs.protected_regular` protection applies
  to sticky folders.

Content that was there before keeps its own owner, group and mode; see
docs/storage.md to open up an existing folder.

## 7. Test first, then go live

Test with a separate instance that uses throwaway folders, a test login and
port 18887 on 127.0.0.1 only:

```bash
cp examples/test.env.example .env.test && chmod 600 .env.test   # then edit
scripts/preflight.sh .env.test
docker compose --env-file .env.test build
docker compose --env-file .env.test up -d
scripts/smoke-test.sh .env.test            # end-to-end checks; must end with ALL CHECKS PASSED
```

To look at it in a browser, open a tunnel from your own computer and leave
it running, then open `http://localhost:18887`, or `https://` if the test
instance uses a certificate:

```bash
ssh -N -L 18887:127.0.0.1:18887 <server>
```

Log in with the password **values** stored in `.env.test`, the text after
the `=` sign, not the setting names. Regular users use
`JHUB_TEST_PASSWORD`; admins use `JHUB_TEST_ADMIN_PASSWORD`. To show both:

```bash
grep -E '^JHUB_TEST_(ADMIN_)?PASSWORD=' .env.test
```

The smoke test uses the first admin and the first regular user in the test
`users.txt`. It restarts the test instance once, and removes what it creates.
The smoke test also checks the shared folder's top (section 6) and that
the hub sets it again after a restart.

Then go live with the real `.env`:

```bash
scripts/preflight.sh
docker compose up -d
docker compose logs -f hub
```

# Setting up a server

Commands below run in the repository folder. First the site settings:

```bash
cp -n .env.example .env && chmod 600 .env    # -n: never over an existing one; then edit it for this server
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

Read [storage.md](storage.md). The commands below, and those of section 3,
use the three folders from `.env`. Set them in your shell from Compose's
reading of `.env` (Compose, installed in section 1, is the only reader of
that file):

```bash
eval "$(scripts/settings.py | grep -E '^JHUB_(HOME|SHARED|SITE)_DIR=')"
```

Then create the folders and markers. They are new, empty folders; on a
server that had an older hub, never use its folders (docs/migration.md).

```bash
sudo mkdir -p -m 755 "$JHUB_HOME_DIR" "$JHUB_SHARED_DIR" "$JHUB_SITE_DIR"
sudo touch "$JHUB_HOME_DIR/.qinglab-jhub-home" "$JHUB_SHARED_DIR/.qinglab-jhub-shared"
```

## 3. Accounts

```bash
sudo cp -n examples/users.example.txt "$JHUB_SITE_DIR/users.txt"   # -n: never over an existing one
sudo nano "$JHUB_SITE_DIR/users.txt"
```

One line per person: their login name and uid, and who is admin. The rules
for each field, and how to check the file: [users.md](users.md).

## 4. Certificate (required for login)

Users log in on the university's page, which then sends them back to the hub
at an `https://` address. So the hub must serve HTTPS with a certificate that
browsers trust and that covers `JHUB_HOSTNAME`.

- **Get it** with certbot on the host, by any method that works for this
  server. The hub reads `$LETSENCRYPT_DIR/live/$TLS_CERT_NAME/` through
  `compose.tls.yaml`, mounted read-only. The private key is never copied
  anywhere.
- **Keep it renewed.** Install certbot's deploy hook once:
  ```bash
  sudo scripts/install-cert-hooks.sh      # prints the hook's path
  sudo certbot renew --dry-run            # checks the renewal itself
  ```
  After each successful renewal, certbot runs the hook, which restarts only
  the hub's proxy; the new proxy reads the new certificate. User sessions and
  running jobs are not affected. A dry run skips deploy hooks, so the hook
  itself is run once by hand when the hub first runs (section 7, going
  live). How certbot proves the domain (for example, freeing port 80) is the
  host's certbot setup, outside this project. If the repository moves, run
  the install script again.
- **Check it** any time: `sudo scripts/preflight.sh` shows whether the
  certificate exists, whether it has expired, its expiry date, and whether it
  covers `JHUB_HOSTNAME`. It needs `sudo` because certbot keeps certificates
  readable by root only.

## 5. University login (one-time registration)

The university's login server authenticates users: its usual page, its
accounts, its MFA. The hub never sees passwords. It receives the login name,
then checks `users.txt`. The hub talks to the login server through OpenID
Connect (OIDC), using the OIDC login of JupyterHub's official
`oauthenticator`. Many university login servers that use CAS offer OIDC on
the same server.

The hub has to be registered once with the university's login (SSO) team. Below,
the hub address is `https://<JHUB_HOSTNAME>:<JHUB_PORT>/`. Ask for:

| Item | Value |
|---|---|
| Client type | Confidential client, authorization code flow |
| Redirect (callback) URI | `<hub address>hub/oauth_callback`, for example `https://hub.example.edu:8887/hub/oauth_callback`, plus one on a test port if you want to test in parallel |
| Scopes | `openid profile` |
| Username | Which field carries the login name |

Put the client ID and secret they issue in `.env` (`OAUTH_CLIENT_ID`,
`OAUTH_CLIENT_SECRET`), and keep `.env` at mode 600. Set
`OPENID_PROVIDER_URL` to the provider that issued the client: the address
whose `/.well-known/openid-configuration` is its discovery document. The hub
reads the login, token, user and logout addresses from that document, and
checks the signature of the provider's ID tokens. Any standard OIDC provider
works; only these values change.

To see which field carries the login name, probe it on a test instance
before going live. It needs the university login: use the OIDC variant at
the end of `examples/test.env.example`, and put your own login name in that
instance's `users.txt` (section 7).

1. Set `OAUTH2_USERNAME_KEY=show-all-fields`, a field that doesn't exist,
   and start the test instance.
2. Log in once. The login fails on purpose, and oauthenticator's error in
   the hub log lists every field the provider sent:
   `docker compose --env-file .env.test logs hub | grep show-all-fields`
3. Pick the field whose value is exactly the login name (such as `jdoe12`),
   set `OAUTH2_USERNAME_KEY` to it in `.env.test` and in `.env`, and run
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
needed either way, but each `up -d` recreates the container, which stops
running jobs: announce it.

- CAS needs no client ID or secret. The CAS server only has to accept the
  hub's return address: `CAS_SERVICE_URL`, by default
  `<hub address>hub/login`. If an earlier service on the same host and port
  was accepted at `<hub address>login`, set that; JupyterHub forwards it to
  `/hub/login`.
- The login name is the CAS user name. `users.txt` applies exactly as with
  OIDC: names not listed are refused.
- Logging out of the hub also ends the university login session.
- After a CAS login, users land on the hub's start page, not on the page
  they had opened (OIDC returns them to that page).
- Check the redirect without logging in:
  `curl -sk -o /dev/null -w '%{redirect_url}\n' <hub address>hub/login`
  should print the CAS server's `login?service=` address with the return
  address in it. One real login confirms the rest.

JupyterHub has no maintained CAS login package, so this one is a JupyterHub
authenticator plugin in this project, `hub/qinglab_jhub/cas.py`, selected by
name (`cas`) like oauthenticator's. It uses JupyterHub's Authenticator API
and the maintained `python-cas` library, which builds the CAS addresses and
checks the login tickets (CAS protocol 3.0).

## 6. Shared folder

There is nothing to run by hand. The hub sets the top of the shared folder
at every start, and nothing inside it (docs/storage.md, "Owners and modes the
hub sets"). What users can do there: docs/user-guide.md, "Your files".

## 7. Test first, then go live

Test with a separate instance that uses throwaway folders, a test login,
port 18887 on 127.0.0.1 only, and its own image name (`qinglab-jhub:test`).
First its settings; edit them (its folders and test passwords; after the
login probe of section 5, also put back the lines its OIDC variant changed):

```bash
cp -n examples/test.env.example .env.test && chmod 600 .env.test   # -n: never over an existing one
```

Set it up like the real one: sections 2 and 3, with a test `users.txt` that
has at least one admin and one regular user. In section 2, set the test
instance's folders instead of the real ones: run this line in place of
section 2's `eval` line, which reads `.env`:

```bash
eval "$(scripts/settings.py .env.test | grep -E '^JHUB_(HOME|SHARED|SITE)_DIR=')"
```

When sections 2 and 3 are done with the line above (the test folders,
their markers and the test `users.txt`):

```bash
sudo scripts/preflight.sh .env.test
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
`users.txt`. It recreates the test instance's container once, and removes
what it creates, except the tools' own caches, settings and state in the
test user's home.

Then go live with the real `.env`, on the image the test passed:

```bash
sudo scripts/preflight.sh
docker tag qinglab-jhub:test qinglab-jhub:latest   # the test image becomes the real hub's
docker compose up -d
docker compose logs -f hub   # until "JupyterHub is now running" (or a refusal); then Ctrl-C
sudo <the hook's path>       # once (section 4), now that the hub runs: restarts only the proxy
docker compose logs -f hub   # the proxy starting again within seconds; then Ctrl-C
```

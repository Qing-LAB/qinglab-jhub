# qinglab-jhub

A JupyterHub research server in one Docker container. Users log in with
their university account on the university's own login page, so the
university handles authentication. They get JupyterLab, terminals, a GPU and
a shared folder, and manage their own Python environments in their home
directories.

## Design

- **Data never lives in the container.** Homes, the shared folder, the user
  list and the hub's state are mounted from the host
  ([storage assumptions](docs/storage.md)). Rebuilding or replacing the
  container doesn't touch them.
- **The university authenticates; no custom login code.** Login uses the
  university login server's OIDC interface through JupyterHub's official
  `oauthenticator`. The hub never sees passwords. It only decides who, among
  authenticated users, may use it (`users.txt`).
- **HTTPS with the host's certificate.** The hub reads the host's
  `/etc/letsencrypt` read-only. After a renewal, only the proxy reloads, so
  running jobs continue.
- **Accounts are declared, not hand-made.** `users.txt` lists each login
  name, its fixed uid, and who is admin. At every start the container
  recreates the accounts and sets the top of the shared folder (owner = the
  admin, mode 3775). It never writes into an existing home, and never
  changes anything inside the shared folder.
- **Nothing site-specific or secret is in this repository.** Host names,
  paths, user names and the login client secret live in `.env` and in the
  site folder on the server. Both are ignored by git; the repository only
  has templates.

## Layout

| Path | What it is |
|---|---|
| `compose.yaml` | The container: mounts, port, shared memory |
| `compose.gpu.yaml`, `compose.tls.yaml` | Optional parts: NVIDIA GPU, certificate |
| `docker/Dockerfile` | The image, with every version pinned |
| `docker/entrypoint.sh` | Checks the mounts, creates accounts from `users.txt`, sets the top of the shared folder, starts JupyterHub |
| `docker/singleuser.sh` | Starts each user's server (group-writable files, PATH) |
| `hub/jupyterhub_config.py` | Hub settings; everything site-specific comes from `.env` |
| `scripts/preflight.sh` | Checks what the hub can't check itself (certificate, port, exposure); changes nothing |
| `scripts/smoke-test.sh` | End-to-end test of a running test instance (logins, servers, GPU, sharing, reloads) |
| `scripts/install-cert-hooks.sh` | Installs certbot renewal hooks |
| `.env.example`, `examples/` | Templates: site settings, test instance, user list |
| `docs/` | Storage, setup, managing users, operations, user guide, migrating from an older hub |

## Quick start

```bash
cp .env.example .env && chmod 600 .env    # then edit it for this server
# storage, accounts, certificate, login registration: see docs/setup.md
scripts/preflight.sh                      # fix every FAIL line
docker compose build
docker compose up -d
```

## What's included

JupyterHub 6.3 with oauthenticator 17.6, JupyterLab 4.7,
jupyter-server-proxy, marimo with its JupyterLab launcher, uv, Python 3.12,
CUDA 13.2 (with `nvcc`), compilers and common command-line tools. Versions
are pinned in `docker/Dockerfile`.

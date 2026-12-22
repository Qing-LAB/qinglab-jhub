# qinglab-jhub

A JupyterHub research server in one Docker container. Users log in with
their university account on the university's own login page, so the
university handles authentication. They get JupyterLab, terminals, a GPU and
a shared folder, and manage their own Python environments in their home
directories ([user guide](docs/user-guide.md)).

## Design

- **One image, one container.** On the server, the project adds a locally
  built image, one container, and, if you install them, certbot renewal
  hooks. Nothing else: no database server (the hub's state is one SQLite
  file), no extra containers, no host packages, and no access to Docker from
  inside the container.
- **Like one shared Unix machine, for trusted users.** JupyterHub starts each
  user's JupyterLab in that container as a process under the uid listed in
  `users.txt`. Ordinary file permissions keep each home private; users can
  see each other's running processes, as on any shared machine. JupyterLab
  opens in the user's home; the shared folder is the link `~/shared`.
  Restarting the container stops everyone's running jobs; a certificate
  renewal doesn't.
- **Users choose their JupyterLab environment.** The default server runs
  the image's basic environment, which users can't change, so it always
  works. Named servers, a built-in JupyterHub feature, run the user's own
  environments, `~/.jupyter-envs/<name>`: copies of the basic one, made at
  their first start, that users extend freely.
- **Data never lives in the container.** Homes, the shared folder, the user
  list and the hub's state are mounted from the host
  ([storage assumptions](docs/storage.md)). Rebuilding or replacing the
  container doesn't touch them.
- **The university authenticates.** Login uses the university login
  server's OpenID Connect interface through JupyterHub's official
  `oauthenticator`, which reads the server's addresses from its discovery
  document. The hub never sees passwords. It only decides who, among authenticated
  users, may use it (`users.txt`). A CAS fallback, off unless chosen in
  `.env`, uses the same login server through the `python-cas` library
  ([setup, section 5](docs/setup.md)). A test mode with shared passwords
  exists for test instances reachable only from the server itself.
- **HTTPS with the host's certificate.** The hub reads the host's
  `/etc/letsencrypt` read-only. After a renewal, only the proxy reloads, so
  running jobs continue.
- **Accounts are declared, not hand-made.** `users.txt` lists each login
  name, its fixed uid, and who is admin or retired. JupyterHub enforces it at
  every start: only listed accounts can log in, admin rights match the file,
  and retired accounts are blocked. The container creates the accounts with
  `useradd`; only a new account gets a home, with the link `~/shared`. It
  sets the top of the shared folder (owner = the first admin listed, the
  shared group, mode 3775). It never writes into an existing home, and never
  changes anything inside the shared folder.
- **Standard extension points, settings in one place.** The little code the
  hub needs is one Python package, `hub/qinglab_jhub`, made of JupyterHub
  plugins (an authenticator and a spawner) and the container's entry point,
  selected by name and configured in `hub/jupyterhub_config.py` like
  JupyterHub's own classes. Site settings live in `.env`, and only Docker
  Compose reads it; the scripts ask Compose for the values.
- **Nothing site-specific or secret is in this repository.** Host names,
  paths, user names and the login client secret live in `.env` and in the
  site folder on the server. Both are ignored by git; the repository only
  has templates.

## Layout

| Path | What it is |
|---|---|
| `compose.yaml` | The container: mounts, port, shared memory, and the default for every setting |
| `compose.gpu.yaml`, `compose.tls.yaml` | Optional parts: NVIDIA GPU, certificate |
| `docker/Dockerfile` | The image, with every version pinned |
| `docker/jupyter_server_config.py` | Settings for every user's server: terminals are login shells, kernels use Unix sockets |
| `hub/jupyterhub_config.py` | Hub settings: who may log in, the login, user servers. Site values come from `.env` and `users.txt` |
| `hub/qinglab_jhub/accounts.py` | Reads and checks `users.txt`; the only code that does |
| `hub/qinglab_jhub/start.py` | The container's entry point: checks the mounts, creates the accounts, sets the top of the shared folder, then runs JupyterHub |
| `hub/qinglab_jhub/spawner.py` | Spawner `user-env`: the default server runs the basic environment, a named one `~/.jupyter-envs/<name>` (copied at its first start); group-writable files |
| `hub/qinglab_jhub/cas.py` | Authenticator `cas`: the CAS login fallback |
| `scripts/settings.py` | Prints the settings as Compose resolves them, for the other scripts |
| `scripts/preflight.sh` | Checks what the hub can't check itself (certificate, port, exposure); changes nothing |
| `scripts/smoke-test.sh` | End-to-end test of a running test instance (logins, servers, kernels, GPU, sharing, reloads) |
| `scripts/install-cert-hooks.sh` | Installs certbot renewal hooks |
| `.env.example`, `examples/` | Templates: site settings, test instance, user list |
| `docs/` | Storage, setup, managing users, operations, user guide, migrating from an older hub |
| `.claude/project-profile.md` | Rules for changing the project (data safety, standard components, plugins, one home per setting), and the map its reviews use |

## Configuration

| What | Where | To apply a change |
|---|---|---|
| Everything about this server: names, port, address, login provider and client, folders, certificate, group, optional parts (`COMPOSE_FILE`) | `.env`, from `.env.example` | `docker compose up -d` |
| Who can log in, their uid, who is admin or retired | `users.txt` in the site folder | `docker compose up -d --force-recreate` |
| Software versions | `ARG` lines in `docker/Dockerfile` | `docker compose build`, test, then `docker compose up -d` |

## Quick start

```bash
cp .env.example .env && chmod 600 .env    # then edit it for this server
# storage, accounts, certificate, login registration: see docs/setup.md
scripts/preflight.sh                      # fix every FAIL line
docker compose build
docker compose up -d
```

Test on a separate instance first (docs/setup.md, section 7).

## What's included

JupyterHub with oauthenticator and python-cas, configurable-http-proxy,
JupyterLab, ipykernel, jupyter-server-proxy, marimo with its JupyterLab
launcher, uv, Python, CUDA (with `nvcc`), compilers and common command-line
tools. The versions are pinned in `docker/Dockerfile`. This is the basic
environment; users' own environments start as copies of it.

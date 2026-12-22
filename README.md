# qinglab-jhub

A JupyterHub research server in one Docker container. Users log in with
their university account on the university's own login page, so the
university handles authentication. They get JupyterLab, terminals, a GPU and
a shared folder, and manage their own Python environments in their home
directories ([user guide](docs/user-guide.md)).

## Who it suits

A research group whose members trust each other, as they would on one
shared Unix machine: everyone works in one container, and only ordinary
file permissions keep people's files apart (see Design below). It is not
meant for users who must be isolated from each other, such as a large class
or the public; for that, JupyterHub's own one-container-per-user setups
(DockerSpawner, or Zero to JupyterHub on Kubernetes) fit better.

## What a server needs

Docker Engine with Compose; for a GPU, the NVIDIA driver and container
toolkit; a certificate for the hub's host name from certbot; the
university's login (OpenID Connect, or CAS as a fallback; setup, section 5);
and host folders for the homes, the shared folder and the
hub's own files, ideally on ZFS. Details and versions:
[setup, section 1](docs/setup.md#1-host-prerequisites) and
[storage](docs/storage.md).

## Design

- **One image, one container.** On the server, the project adds a locally
  built image, one container, and, if you install it, a certbot deploy
  hook. Nothing else: no database server (the hub's state is one SQLite
  file), no extra containers, no host packages, and no access to Docker from
  inside the container.
- **Like one shared Unix machine, for trusted users.** JupyterHub starts each
  user's JupyterLab in that container as a process under the uid listed in
  `users.txt`. Ordinary file permissions keep each home private; users can
  see each other's running processes, and the hub's admins can open users'
  servers, as on any shared machine. JupyterLab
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
  users, may use it (`users.txt`). `JHUB_AUTH` in `.env` picks the login:
  `oidc` (the default), or `cas`, a fallback that uses the same login server
  through the `python-cas` library
  ([setup, "CAS fallback"](docs/setup.md#cas-fallback)). A test mode with shared passwords
  exists for test instances reachable only from the server itself.
- **HTTPS with the host's certificate.** The hub reads the host's Let's
  Encrypt folder read-only. After a renewal, only the proxy reloads, so
  running jobs continue.
- **Accounts are declared, not hand-made.** `users.txt` lists each login
  name, its fixed uid, and who is admin or retired. JupyterHub enforces it at
  every start: only listed accounts can log in, admin rights match the file,
  and retired accounts are blocked. The container creates the accounts with
  `useradd`; only a new account gets a home, with the link `~/shared`. It
  sets the top of the shared folder, and never writes into an existing home
  or anything inside the shared folder ([storage](docs/storage.md)). On a
  conflict it refuses to start and says what to change.
- **Standard extension points, settings in one place.** The little code the
  hub needs is one Python package, `hub/qinglab_jhub`, made of JupyterHub
  plugins (an authenticator and a spawner) and the container's entry point,
  selected by name and configured in `hub/jupyterhub_config.py` like
  JupyterHub's own classes. Site settings live in `.env`, and only Docker
  Compose reads it; the scripts ask Compose for the values.
- **Nothing site-specific or secret is in this repository.** Host names,
  paths, user names and the login client secret live in `.env`, in the site
  folder on the server, and in `compose.local.yaml` for a site's own Compose
  additions. All are ignored by git; the repository only has templates.
- **Moving from an older hub changes none of its data.** The new hub starts
  with new folders and shows the old ones read-only; people copy what they
  need ([migration](docs/migration.md)).

## Layout

| Path | What it is |
|---|---|
| `compose.yaml` | The container: mounts, port, shared memory, and the defaults of the settings |
| `compose.gpu.yaml`, `compose.tls.yaml` | Optional parts: NVIDIA GPU, certificate |
| `docker/Dockerfile` | The image; the versions of its main components are pinned |
| `docker/jupyter_server_config.py` | Settings for every user's server: kernels use Unix sockets |
| `hub/jupyterhub_config.py` | Hub settings: who may log in, the login, user servers. Site values come from `.env` and `users.txt` |
| `hub/qinglab_jhub/accounts.py` | Reads and checks `users.txt`; the only code that does |
| `hub/qinglab_jhub/start.py` | The container's entry point: checks the settings and mounts, creates the accounts, sets what docs/storage.md lists, then runs JupyterHub |
| `hub/qinglab_jhub/spawner.py` | Spawner `user-env`: the default server runs the basic environment, a named one `~/.jupyter-envs/<name>` (copied at its first start) |
| `hub/qinglab_jhub/cas.py` | Authenticator `cas`: the CAS login fallback |
| `scripts/settings.py` | Prints the settings as Compose resolves them, for the other scripts |
| `scripts/preflight.sh` | Checks what the hub can't check itself (certificate, port, exposure); changes nothing |
| `scripts/smoke-test.sh` | End-to-end test of a running test instance (logins, servers, kernels, GPU, sharing, reloads) |
| `scripts/install-cert-hooks.sh` | Installs the certbot deploy hook, which reloads the proxy after a renewal |
| `.env.example`, `examples/` | Templates: site settings, test instance, user list |
| `docs/` | The documents listed under [Documentation](#documentation) |
| `LICENSE` | MIT + No Claude (MITNC-1.0) |
| `.claude/project-profile.md` | Rules for changing the project (data safety, standard components, plugins, one home per setting), and the map its reviews use |

## Configuration

| What | Where | To apply a change |
|---|---|---|
| Everything about this server: names, port, address, login provider and client, folders, certificate, group, optional parts (`COMPOSE_FILE`) | `.env`, from `.env.example` | `docker compose up -d` |
| Who can log in, their uid, who is admin or retired | `users.txt` in the site folder | Recreate the container ([users, "Apply a change"](docs/users.md#apply-a-change)) |
| Software versions | `ARG` lines in `docker/Dockerfile` | Build and test the test image, then promote it ([operations](docs/operations.md#update-the-software)) |

## Quick start

1. Settings, storage, accounts, certificate and login registration:
   [setup](docs/setup.md), its start and sections 1 to 6.
2. Test on a separate instance, then go live:
   [setup, section 7](docs/setup.md#7-test-first-then-go-live).

## Documentation

| Document | For | What it covers |
|---|---|---|
| [setup.md](docs/setup.md) | The administrator, once per server | Settings, host, folders, accounts, certificate, login registration, test, going live |
| [storage.md](docs/storage.md) | The administrator | What the host folders must provide, what the hub sets on them, snapshots and backups, moving to another server |
| [users.md](docs/users.md) | The administrator | `users.txt`: who can log in, uids, admins, retired accounts; applying a change |
| [operations.md](docs/operations.md) | The administrator | What stops running jobs, updating the software, certificates, the login secret, logs and status, backups |
| [migration.md](docs/migration.md) | The administrator, once | Replacing an older hub without changing its data |
| [user-guide.md](docs/user-guide.md) | Everyone who logs in | Files and sharing, JupyterLab environments, Python environments for notebooks, the GPU, marimo and web apps, privacy, files from an older hub, long jobs |

## What's included

JupyterHub with oauthenticator and python-cas, configurable-http-proxy,
JupyterLab, ipykernel, jupyter-server-proxy, marimo with its JupyterLab
launcher, uv, Python, CUDA (with `nvcc`), compilers and common command-line
tools. The main versions are pinned in `docker/Dockerfile`; their
dependencies are resolved when the image is built, which is why every build
is tested before it goes live ([operations](docs/operations.md)). This is
the basic environment; users' own environments start as copies of it.

## License

MIT + No Claude License (MITNC-1.0), SPDX identifier
`LicenseRef-MITNC-1.0`: the MIT license's terms for everyone except
Anthropic, its affiliates and their systems. It is source-available, not an
OSI open-source license. The full text is in [LICENSE](LICENSE).

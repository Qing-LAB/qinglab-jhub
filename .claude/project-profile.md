# qinglab-jhub — project profile (contract-discipline)

The rules map for changes and reviews of this project: what the rules are,
which document owns which code, and how to check a change. The repository is
public: nothing site-specific, personal or secret goes in this file.

- code globs: `hub/*.py`, `hub/**/*.py`, `hub/pyproject.toml`, `docker/*`, `compose*.yaml`, `scripts/*`, `.env.example`, `examples/*`
- destructive commands: refuse
- busy lock:
- python: /usr/bin/python3
- src: hub
- package: qinglab_jhub
- env:
- plan:
- ask first: git push, docker compose up, docker compose down, docker compose restart, docker compose stop, docker compose rm
- tool traces:

`ask first` names the commands that act on the real hub: in the repository
folder, `docker compose` without `--env-file` uses `.env`, the live site.
Test instances are always named with `--env-file .env.test`.

## Principles

These hold for every change. README.md (*Design*) describes the system they
keep.

1. **Data comes first.** User data (homes, the shared folder, the site
   folder) lives only on host folders mounted into the container; the image
   and the container are disposable. No project code deletes, moves or
   empties anything in those folders, or changes ownership or permissions
   inside them: `qinglab_jhub.start` only creates missing accounts and new
   homes, and sets the top of the shared folder. No tools that can delete
   (tmpfiles rules, cleanup jobs, `rsync --delete`, `chown -R`). On anything
   wrong (a folder not mounted, an invalid `users.txt`, a uid clash) the
   container refuses to start with a clear message; it never guesses. The
   only exception is the smoke test, which removes what it created itself,
   and only on a test instance.
2. **Standard components before code.** Use what JupyterHub,
   oauthenticator, Docker Compose and other maintained projects provide:
   their settings, plugins and documented behaviour. Code is written only
   where no maintained component does the job, and its module docstring
   says why. No unmaintained or obsolete plugins. The smallest design that
   meets the need: no speculative options, no mechanism for a single rule,
   no tool with capabilities the job doesn't need near user data.
3. **Code is a framework plugin, not a patch.** All project code is the
   package `hub/qinglab_jhub`, installed into the image, each module at a
   documented extension point: authenticators and spawners through
   JupyterHub's entry points, selected by name in `jupyterhub_config.py`;
   the container start through Docker's `ENTRYPOINT`. Options are traitlets
   (`config=True`), set in `jupyterhub_config.py`, like JupyterHub's own
   classes. Public APIs only: subclass, override documented methods, call
   `super()`; no monkeypatching, no copied upstream code, no private
   methods, no edited installed packages. Scripts in `scripts/` are operator
   tools; the hub depends on none of them.
4. **Every setting and every fact has one home** (the table below). Scripts
   take settings from `scripts/settings.py`, which asks Compose; they never
   source `.env` or repeat a default. One reader per file format, one
   definition per constant. A change that replaces a mechanism removes the
   old code, settings and documents in the same change.
5. **Users are trusted**, as on one shared Unix machine. Home privacy comes
   from file permissions; no isolation between users is added.
6. **The repository is public.** Nothing site-specific or personal: host
   names, institution names and login addresses, user names, uids, emails,
   IP addresses, server paths, secrets. They live in the git-ignored `.env*`,
   `users.txt` and `compose.local.yaml`; templates use `example.edu`-style
   placeholders.

## Where the rules live

| Document | Owns | Code that answers to it |
|---|---|---|
| README.md, *Design* and *Configuration* | What the system is; where each kind of setting is changed | all |
| This profile, *Principles* | How the project is changed | all |
| `docs/storage.md` | Host folders, their markers, ZFS assumptions | `compose.yaml` mounts, `qinglab_jhub/__init__.py`, `start.check_mounts` |
| `docs/users.md` | `users.txt`: format, admin, retired, adding and removing users | `accounts.py`, the accounts part of `jupyterhub_config.py`, `start.py` |
| `docs/setup.md` | `.env` settings, certificate, login registration (OIDC, CAS), test instance | `compose*.yaml`, `.env.example`, `examples/`, `jupyterhub_config.py`, `cas.py`, `preflight.sh`, `install-cert-hooks.sh` |
| `docs/operations.md` | Restarts, software updates, certificate renewal | `install-cert-hooks.sh`, `docker/Dockerfile` |
| `docs/user-guide.md` | What users see: environments, named servers, kernels, the shared folder | `spawner.py`, `docker/jupyter_server_config.py`, `docker/Dockerfile` |
| `docs/migration.md` | Moving from an older hub | — |

Where each setting lives (principle 4):

| What | Its one home | Read by |
|---|---|---|
| Values for one server | `.env` (from `.env.example`) | Docker Compose only |
| Defaults of every setting; derived values such as the public address | `compose.yaml` | Docker Compose |
| Accounts | `users.txt` in the site folder | `qinglab_jhub.accounts` only |
| Hub and plugin settings, settings derived from others (the logins' return addresses), checks of bad combinations | `hub/jupyterhub_config.py` | JupyterHub |
| Paths inside the container, the proxy's pid file | `hub/qinglab_jhub/__init__.py` | the package, `jupyterhub_config.py`, `scripts/settings.py`; `compose.yaml` mounts the same paths |
| Software versions, the image's layout | `ARG` lines and paths in `docker/Dockerfile` | the image build |

## Prior art

JupyterHub and its maintained plugins, as installed in the image, are the
reference: this project is a thin layer on them. They live at
`/opt/jupyterhub/venv/lib/python3.12/site-packages/` in the image. Read them
with `docker run --rm --entrypoint cat qinglab-jhub:latest <path>`, or copy
them to a scratch folder with `docker create` and `docker cp`. Trusted for
what each setting and extension point does; their framework (how a plugin
divides the work) is followed here. Not taken from them: their defaults
where this project's documents decide otherwise (`allow_existing_users`,
the OAuth scopes and claim names).

| Concern | Read whole |
|---|---|
| Who may log in; admin rights; roles at start | `jupyterhub/auth.py` (Authenticator), `jupyterhub/app.py` (`init_users`, `init_role_assignment`, `init_blocked_users`), `jupyterhub/roles.py` |
| A login plugin: settings, handlers, logout | `oauthenticator/oauth2.py`, `oauthenticator/oidc.py`; `cas.py` (python-cas) for the CAS client |
| User servers: how they start, as whom, with which environment | `jupyterhub/spawner.py` (Spawner, LocalProcessSpawner) |

Settled by reading these sources: `allow_existing_users` defaults to on
when `allowed_users` is set; a role in `load_roles` with a `users` list gets
exactly those members at every start, the `user` role included; blocked users
lose all roles at start; OIDCOAuthenticator takes the logout address from the
provider's `end_session_endpoint` unless one is set; a spawner's start error
reaches the user's start page through the progress stream, while the REST API
answers it with a plain 500.

## Layers

1. The image: `docker/Dockerfile` (software, versions, layout) and
   `docker/jupyter_server_config.py` (every user server).
2. The package `hub/qinglab_jhub`: `__init__` (paths; no imports) ←
   `accounts` (standard library only) ← `start`. `spawner` and `cas` import
   JupyterHub and their libraries, never `start`. No module imports
   `jupyterhub_config.py`.
3. `hub/jupyterhub_config.py`: settings; imports the package's paths and
   `accounts`; selects plugins by entry-point name.
4. `compose*.yaml`: the container and the defaults; `.env` gives the values.
5. `scripts/`: operator tools on the host; settings only through
   `settings.py`.

## Parts

For a whole-system round. Every file of the project lies in one part; each is
read whole. The rule list every reviewer asks of its part: *Principles*
above.

| Part | Documents | Files |
|---|---|---|
| Accounts and logins | `docs/users.md`, `docs/storage.md`, `docs/setup.md`, `docs/migration.md` | `hub/qinglab_jhub/__init__.py`, `accounts.py`, `start.py`, `cas.py`; `hub/jupyterhub_config.py`; `compose.yaml`, `compose.gpu.yaml`, `compose.tls.yaml`; `.env.example`; `examples/` |
| User servers and the image | `docs/user-guide.md` | `hub/qinglab_jhub/spawner.py`; `hub/pyproject.toml`; `docker/Dockerfile`, `docker/jupyter_server_config.py`; `.dockerignore` |
| Operations | `docs/operations.md` | `scripts/settings.py`, `preflight.sh`, `install-cert-hooks.sh`, `smoke-test.sh`; `.gitignore`, `.gitattributes` |
| Overview (serves every part) | `README.md`, this profile | — |

## Milestones

There is no plan file in the repository. A whole-system round is due before
the hub first goes live on a server, after a major-version update of
JupyterHub or oauthenticator, and when the person asks for one.

## Code that runs elsewhere

- The package and `jupyterhub_config.py` run in the container (the image's
  venv, Python 3.12, JupyterHub installed). Checked by `docker compose build`
  and the smoke test.
- On the host, with the system `python3`: `scripts/settings.py` imports
  `qinglab_jhub/__init__.py`, and the server plan checks `users.txt` with
  `cd hub && PYTHONPATH=. python3 -m qinglab_jhub.accounts <file>`. So
  `__init__.py` imports nothing and `accounts.py` only the standard library.
- The certbot deploy hook that `install-cert-hooks.sh` writes runs on the
  host as root, from certbot, under `/bin/sh`: POSIX shell only.

## Shared answers to check first

- **`users.txt`'s format and the Account fields** (`accounts.load`): read by
  `jupyterhub_config.py` (allowed, blocked, roles), `start.py`, the smoke
  test, the checker, `docs/users.md`, `examples/users.example.txt`, and every
  server's existing `users.txt`.
- **Container paths and the proxy pid file** (`__init__.py`): the
  `compose.yaml` mount targets (must agree; `settings.py` fails if not),
  `jupyterhub_config.py`, `start.py`, `settings.py` and through it
  `preflight.sh`, `smoke-test.sh`, `install-cert-hooks.sh` — and the hook
  already installed on servers, which keeps the path it was written with.
- **Setting names** in `compose.yaml` and `.env.example`: every server's
  `.env`, the documents, `jupyterhub_config.py`, oauthenticator's own
  environment variables (`OPENID_PROVIDER_URL`, `OAUTH_*`). A renamed setting
  breaks existing `.env` files.
- **`settings.py`'s output names**: `preflight.sh`, `smoke-test.sh`,
  `install-cert-hooks.sh`, `docs/setup.md`.
- **The public address** (derived in `compose.yaml`): the logins' return
  addresses, registered with the university.
- **Entry-point names** `cas` and `user-env` (`hub/pyproject.toml`) ↔
  `jupyterhub_config.py`.
- **The environment folders** `~/.jupyter-envs/<name>` and
  `<name>.partial` (`spawner.py`) ↔ `docs/user-guide.md` and users' existing
  folders.

## Running the project's code in isolation

Most of the code needs JupyterHub, so it runs only in the image.
`compare_head.py` (with `python`, `src` and `package` above) works for the
modules that use only the standard library: `qinglab_jhub` and
`qinglab_jhub.accounts`. For the rest, build the last release's image from
`compare_head.py --unpack-to <dir>`:
`docker build -t qinglab-jhub:old -f <dir>/docker/Dockerfile <dir>`.

## Tests

- **What earns a check**: a behaviour the documents promise that a person
  relies on — who can log in and with which rights, a refusal that protects
  data, ownership and permissions of homes and the shared folder, which
  environment a server runs from, the certificate reload, the shared-folder
  rules. Not wording, constants or how the code is arranged.
- **The suite**: `scripts/smoke-test.sh .env.test`, against the test
  instance (from `examples/test.env.example`: test login, 127.0.0.1,
  throwaway folders). About 4 minutes. It restarts that instance; throwaway
  containers get scratch folders. Reviewers read it and never run it.
- **On the old code**: build `qinglab-jhub:old` (above), then
  `JHUB_IMAGE=qinglab-jhub:old docker compose --env-file .env.test up -d`
  (the shell's value overrides the env file's) and run the new
  `smoke-test.sh` with `JHUB_IMAGE=qinglab-jhub:old` set the same way. A new
  check must FAIL there, on its own line. Afterwards:
  `docker compose --env-file .env.test up -d`.
- **What a test may write**: the test instance's throwaway folders and its
  own scratch folder, and it removes only what it created.

## Pages

None: the project has no pages of its own; JupyterHub's are upstream's.

## Review

Rounds as the `review-round` skill says. Before any push, the outgoing
commits are searched for this server's host names, institution names and
login addresses, user names, emails, IP addresses and keys (principle 6).

## Not a finding here

- Users seeing each other's processes, command lines (the marimo launcher's
  token) or local ports: users are trusted (principle 5).
- Kernels on Unix sockets, with ipykernel's one remaining receive-only TCP
  pipe; one venv for the hub and the basic environment; the CAS plugin
  serving `/login` and `/logout` (as oauthenticator serves `/logout`).
- The image build needing network access.
- A case that needs the container's files, or the hub's database, edited by
  hand.
- A `<name>.partial` folder left by an interrupted copy: nothing deletes in
  homes (principle 1); the server says what to do.

## Off limits

`.env` and every `.env.*` except `.env.example`; any `users.txt`; the home,
shared and site folders of every instance, the test instance's included;
`/etc/letsencrypt`; `compose.local.yaml`; `.git`. Reviewers start, stop and
enter no container; reading an image's files with `docker run --rm` is
allowed.

## Releases

None yet: no tags, no changelog, and no review records in the repository.
Findings live in the code and documents they changed. The package version is
in `hub/pyproject.toml`. Open work is reported to the person; there is no
plan file in the repository.

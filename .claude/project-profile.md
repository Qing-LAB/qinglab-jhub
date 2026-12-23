# qinglab-jhub — project profile (contract-discipline)

The rules map for changes and reviews of this project: what the rules are,
which document owns which fact and which code, and how to check a change. The
repository is public: nothing site-specific, personal or secret goes in this
file.

- code globs: `hub/*.py`, `hub/**/*.py`, `hub/pyproject.toml`, `docker/*`, `compose*.yaml`, `scripts/*`, `.env.example`, `examples/*`
- destructive commands: refuse
- busy lock:
- python: /usr/bin/python3
- src: hub
- package: qinglab_jhub
- env:
- plan:
- ask first: git push, docker compose up, docker compose build, docker compose down, docker compose restart, docker compose stop, docker compose rm
- tool traces:

`ask first` names the commands that act on the real hub: in the repository
folder, `docker compose` without `--env-file` uses `.env`, the live site.
Test instances are always named with `--env-file .env.test`.

## Principles

These hold for every change, and every reviewer asks them of its part.
README.md (*Design*) describes the system they keep.

1. **Data comes first.** User data (homes, the shared folder, the site
   folder) lives only on host folders mounted into the container; the image
   and the container are disposable. No project code deletes, moves or
   empties anything in those folders, or changes owner or permissions inside
   them. The container's start does exactly this: it creates missing
   accounts and new homes, sets the top of the shared folder, and keeps the
   hub's state folder private (mode 700). No tools that can delete
   (tmpfiles rules, cleanup jobs, `rsync --delete`, `chown -R`). The only
   exception is the smoke test, which removes what it created itself, and
   only on a test instance.
2. **Detect and refuse; never repair.** On a conflict or an invalid setting
   (a folder not mounted, an invalid `users.txt`, a uid or group clash), the
   container refuses to start. Nothing is guessed, resolved or worked around
   automatically, and no extra machinery checks ahead for it. Every refusal
   says what is wrong, what to change, and where to look: the file or
   setting, and the document section.
3. **Standard components before code.** Use what JupyterHub,
   oauthenticator, Docker Compose and other maintained projects provide:
   their settings, plugins, documented behaviour and defaults. Where the
   framework has a setting for something, set it; never re-make it as code
   or as a new option, and never restate one of its defaults. Code is written
   only where no maintained component does the job, and its module docstring
   says why, measured against the framework's own way. No unmaintained or
   obsolete plugins. The smallest design that meets the need: no speculative
   options or values, no mechanism for a single rule, no tool with
   capabilities the job doesn't need near user data.
4. **Code is a framework plugin, not a patch.** All project code is the
   package `hub/qinglab_jhub`, installed into the image. The authenticator
   and the spawner plug into JupyterHub's entry points and are selected by
   name in `jupyterhub_config.py`; the start is Docker's `ENTRYPOINT`;
   `accounts` is the `users.txt` reader both use. Options the project adds
   are traitlets (`config=True`), set in `jupyterhub_config.py`. Public APIs
   only: subclass, override documented methods, call `super()`. A message
   meant for a person goes through the framework's channel for it
   (`web.HTTPError` from an authenticator, `SpawnException` from a spawner).
   No monkeypatching, no copied upstream code, no private methods, no edited
   installed packages. Scripts in `scripts/` are operator tools; the hub
   depends on none of them.
5. **One home, one shape.** Every setting, rule and fact has one home (the
   tables below); other documents link to it instead of restating it.
   Scripts take settings and container paths from `scripts/settings.py`,
   which asks Compose and the package; they never source `.env` or repeat a
   default. One reader per file format, one definition per constant. Things
   of the same kind are written the same way: every login plugin's settings
   are set as traits from `env()` in `jupyterhub_config.py`, every refusal
   has the shape of principle 2. A change that replaces a mechanism removes
   the old code, settings and documents in the same change.
6. **Users are trusted**, as on one shared Unix machine. Home privacy comes
   from file permissions. Admins can open any user's server, as root can on a
   shared machine (JupyterHub's `admin` role). No isolation between users is
   added; the documents say plainly what is private and from whom.
7. **Migration is conservative.** A migration never changes old data. The
   new hub gets new, empty folders; the old folders stay where they are and
   are shown read-only inside the hub, and people copy what they need,
   following the documented categories (their own, the group's, public,
   environments). Nothing decides automatically where old data belongs.
8. **The repository is public.** Nothing site-specific or personal: host
   names, institution names and login addresses, user names, uids, emails,
   IP addresses, server paths, secrets. They live in the git-ignored `.env*`,
   `users.txt` and `compose.local.yaml`; templates use `example.edu`-style
   placeholders.

## Where the rules live

Each fact has one owning document. The others link to it.

| Document | Owns | Code that answers to it |
|---|---|---|
| README.md | What the system is, who it suits, what a server needs (in short, linking setup §1), how it works (source files, build, container, start, the host folders it mounts; in short, linking their owners), its layout and documents, where each kind of setting is changed, maintenance and later updates and moves (in short, linking their owners), the licence. It describes and links; it states no rule another document owns | `LICENSE` |
| `docs/storage.md` | The host folders, their markers and the mount checks; the owners and modes the hub sets (new homes, the shared folder's top, the state folder); snapshots (making and removing them, Docker's own left to Docker) and backups; moving to another server | `qinglab_jhub/__init__.py` (paths), `compose.yaml` mounts, `start.py` (mounts, homes, shared top, state), the Dockerfile's `/etc/skel` link |
| `docs/users.md` | `users.txt`: format, the rules the start checks on accounts, the shared group's name and number, adding, removing, admins, retired accounts, the checker; what an admin can do | `accounts.py`, `start.py` (accounts), the accounts part of `jupyterhub_config.py`, `examples/users.example.txt` |
| `docs/setup.md` | `.env` settings; the logins (OIDC, CAS) and their registration; the certificate (getting it, the renewal hook, checking it); the test instance | `compose*.yaml`, `.env.example`, `examples/test.env.example`, the address, TLS and login parts of `jupyterhub_config.py`, `cas.py`, `settings.py`, `preflight.sh`, `install-cert-hooks.sh` |
| `docs/operations.md` | Running the hub: what a restart stops, software updates (test image, then promote), the checks after a host upgrade, cleaning up Docker leftovers, logs | the Dockerfile's `ARG` versions; `compose.yaml`'s `logging`; the smoke test as the update's test |
| `docs/user-guide.md` | What users see and do: servers and environments, the shared folder's rules for users, privacy, files from an older hub | `spawner.py`, `docker/jupyter_server_config.py`, the user-server part of `jupyterhub_config.py`, the Dockerfile's software |
| `docs/migration.md` | Moving from an older hub: the steps, the old data's read-only view (its `compose.local.yaml`), moving large data, rollback. What users copy where is the user guide's | — |
| This profile | How the project is changed: principles, owners, tests, reviews | all |

Where each setting lives (principle 5):

| What | Its one home | Read by |
|---|---|---|
| Values for one server | `.env` (from `.env.example`; a test instance from `examples/test.env.example`) | Docker Compose only |
| Defaults of every setting (an optional part's own, such as `LETSENCRYPT_DIR`, in its file); derived values such as the public address | `compose.yaml` | Docker Compose |
| A site's own Compose additions (such as the old data's read-only mounts) | `compose.local.yaml`, git-ignored, listed in `COMPOSE_FILE` | Docker Compose |
| Accounts | `users.txt` in the site folder | `qinglab_jhub.accounts` only |
| Hub and plugin settings, settings derived from others (the logins' return addresses), checks of bad combinations | `hub/jupyterhub_config.py` | JupyterHub |
| Paths inside the container, the proxy's pid file | `hub/qinglab_jhub/__init__.py` | the package, `jupyterhub_config.py`, `scripts/settings.py` and through it every script. `compose.yaml`'s mount targets and the Dockerfile's `/etc/skel/shared` link spell them again because they can't import them; `settings.py` fails if the mounts disagree |
| Software versions, the image's layout | `ARG` lines and paths in `docker/Dockerfile` | the image build |
| Jupyter settings of every user server | `docker/jupyter_server_config.py` (`/etc/jupyter`) | every user server, whatever its environment |
| conda's settings for every user: where environments and downloads go | the `conda config --system` lines in `docker/Dockerfile` (`/opt/conda/.condarc`, beside Miniforge's own, which set the channel) | every user's conda and mamba |

## Prior art

JupyterHub and its maintained plugins, as installed in the image, are the
reference: this project is a thin layer on them. They live at
`/opt/jupyterhub/venv/lib/python3.12/site-packages/` in the image. Read them
with `docker run --rm --entrypoint cat qinglab-jhub:latest <path>`, or copy
them to a scratch folder with `docker create` and `docker cp`. Trusted for
what each setting and extension point does; their framework (how a plugin
divides the work) is followed here. Not taken from them: their parameters
where this project's documents decide otherwise (`allow_existing_users`, the
OAuth scopes and claim, timeouts).

| Concern | Read whole |
|---|---|
| Who may log in; admin rights; roles at start | `jupyterhub/auth.py` (Authenticator), `jupyterhub/app.py` (`init_users`, `init_role_assignment`, `init_blocked_users`), `jupyterhub/roles.py` |
| A login plugin: settings, handlers, logout, errors | `oauthenticator/oauth2.py`, `oauthenticator/oidc.py`; `cas.py` (python-cas) for the CAS client |
| User servers: how they start, as whom, with which environment, and how a start error reaches the person | `jupyterhub/spawner.py` (Spawner, LocalProcessSpawner, SpawnException), `jupyterhub/user.py` (`spawn`), `jupyterhub/handlers/pages.py` (SpawnHandler) |
| Which environment a marimo notebook runs in | `marimo_jupyter_extension/__init__.py` and `handlers.py` (resolve-kernel, create-stub, set-venv); `marimo/_session/_venv.py`, `marimo/_session/managers/ipc.py` |

Settled by reading these sources:

- Login and roles: `allow_existing_users` defaults to on for the base
  Authenticator (the CAS and test logins) when `allowed_users` is set, and to
  off for oauthenticator (OIDC); this project sets it off for all. A role in
  `load_roles` with a `users` list gets exactly those members at every start,
  the `user` role included. Blocked users lose all roles at start. The
  `admin` role can open every user's server. Deleting a user on the admin
  page shuts them out only until the next start.
- JupyterHub's own account creation (`LocalAuthenticator`,
  `create_system_users`) is not used: it only logs a failure and starts
  anyway, checks names but not uids, and runs for every user in the hub's
  database.
- OIDCOAuthenticator takes the logout address from the provider's
  `end_session_endpoint` unless one is set.
- User servers: `start()` runs under `start_timeout` and is cancelled when
  it expires; a child process it started keeps running. An error that is
  not an `HTTPError`, raised in a start's first second, reaches the person
  as a generic "500 Unhandled error" page; a `SpawnException` (JupyterHub
  6.0) reaches them with its message, both on the start link and on the
  progress page. Its reason must not be `timeout` or `error`, which
  JupyterHub replaces with a fixed text.
  `LocalProcessSpawner.popen_kwargs` passes Popen arguments such as
  `umask`. Terminals run `$SHELL -l` when the server has no terminal of its
  own (jupyter_server_terminals), and `SHELL` comes from the account.
- certbot: `certbot renew --dry-run` skips deploy hooks, and certbot keeps
  `live/` readable by root only.
- marimo: the launcher starts `marimo edit --sandbox` with
  `MARIMO_SANDBOX_AUTO=1`. Its environment picker lists the Python
  kernelspecs; resolve-kernel runs a kernelspec's `argv[0]` and returns its
  `sys.prefix`, which create-stub and set-venv write into the notebook's
  PEP 723 header as `[tool.marimo.venv] path`. marimo then starts that
  notebook's kernel as `<path>/bin/python -m marimo._ipc.launch_kernel`. The
  environment needs marimo, msgspec and pyzmq; without them marimo puts the
  folder its own come from (all of the server environment's site-packages)
  on `PYTHONPATH`, ahead of the environment's packages, when the Python
  minor version matches the server's, and refuses otherwise. The built-in
  `python3` kernelspec's `argv[0]` is `python`, which a user server's PATH
  (the environment's `bin` last) finds as `/usr/bin/python`: marimo resolves
  that kernel to `/usr`.
- conda (Miniforge): with `/opt/conda` owned by root, conda puts a user's
  environments and downloads in `~/.conda` by itself; mamba 2 doesn't (it
  fails on `/opt/conda/envs`) unless `envs_dirs` and `pkgs_dirs` name
  `~/.conda/envs` and `~/.conda/pkgs`, which then serve both.
  `etc/profile.d/conda.sh` gives login shells `conda` (it prepends
  `/opt/conda/condabin`, which holds only `conda` and `mamba`) and
  `conda activate`. Kernels don't run conda's activation scripts. IPython's
  `%conda` finds conda through the environment's `conda-meta/history`.
  Miniforge's `.condarc` sets `channels: [conda-forge]` but leaves
  `default_channels` at Anaconda's repository. Pointing `defaults` at
  conda-forge (`default_channels` or `custom_multichannels`) makes conda
  and mamba resolve `-c defaults` to conda-forge, but also makes conda call
  conda-forge `defaults`: `conda env export` writes
  `channels: [defaults, conda-forge]`, and `conda list` leaves the channel
  blank. `allowlist_channels: [conda-forge]` refuses `-c defaults` but not
  an environment file that names it (`conda env create -f`). So the image
  leaves `defaults` as conda defines it, and the user guide says to replace
  it in environment files.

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

For a whole-system round. Each part is one owning document and the code that
answers to it, so a reviewer reads a part against one owner. Every file of
the project lies in one part; each is read whole. The rule list every
reviewer asks of its part: *Principles* above.

| Part | Documents | Files |
|---|---|---|
| A · Accounts and storage | `docs/users.md`, `docs/storage.md` | `hub/qinglab_jhub/__init__.py`, `accounts.py`, `start.py`; `examples/users.example.txt` |
| B · Settings, logins and the certificate | `docs/setup.md` | `hub/jupyterhub_config.py`, `hub/qinglab_jhub/cas.py`; `compose.yaml`, `compose.gpu.yaml`, `compose.tls.yaml`; `.env.example`, `examples/test.env.example`; `scripts/settings.py`, `preflight.sh`, `install-cert-hooks.sh` |
| C · User servers and the image | `docs/user-guide.md` | `hub/qinglab_jhub/spawner.py`, `hub/pyproject.toml`; `docker/Dockerfile`, `docker/jupyter_server_config.py`; `.dockerignore` |
| D · Running, migration and tests | `docs/operations.md`, `docs/migration.md` | `scripts/smoke-test.sh`; `.gitignore`, `.gitattributes` |
| Overview (serves every part) | `README.md`, this profile | — |

`jupyterhub_config.py` lies in part B; parts A and C read its accounts and
user-server sections as code that answers to their documents.

## Milestones

There is no plan file in the repository. A whole-system round is due before
the hub first goes live on a server, after a major-version update of
JupyterHub or oauthenticator, and when the person asks for one.

## Code that runs elsewhere

- The package and `jupyterhub_config.py` run in the container (the image's
  venv, Python 3.12, JupyterHub installed). Checked by
  `docker compose --env-file .env.test build` and the smoke test
  (docs/operations.md, "Update the software").
- On the host, with the system `python3`: `scripts/settings.py` imports
  `qinglab_jhub/__init__.py`, and `docs/users.md`'s check runs
  `PYTHONPATH=hub python3 -B -m qinglab_jhub.accounts <file>`. So
  `__init__.py` imports nothing and `accounts.py` only the standard library.
- `docker/jupyter_server_config.py` runs in every user server, including
  environments users build with another Python: it imports nothing.
- The certbot deploy hook that `install-cert-hooks.sh` writes runs on the
  host as root, from certbot, under `/bin/sh`: POSIX shell only.

## Shared answers to check first

- **`users.txt`'s format and the Account fields** (`accounts.load`): read by
  `jupyterhub_config.py` (allowed, blocked, roles), `start.py`, the smoke
  test, the checker, `docs/users.md`, `examples/users.example.txt`, and every
  server's existing `users.txt`.
- **Container paths and the proxy pid file** (`__init__.py`): the
  `compose.yaml` mount targets (must agree; `settings.py` fails if not), the
  Dockerfile's `/etc/skel/shared` link, the user guide's `/mnt/shared`,
  `docs/storage.md`'s table and its `/mnt/shared`, the README's "How it works"
  (its diagram and table),
  `jupyterhub_config.py`, `start.py`,
  `settings.py` and through it `preflight.sh`, `smoke-test.sh`,
  `install-cert-hooks.sh` — and the hook already installed on servers, which
  keeps the pid file path it was written with.
- **Setting names** in `compose.yaml` and `.env.example`: every server's
  `.env`, the documents, `jupyterhub_config.py`, `start.py` (reads
  `JHUB_SHARED_GROUP`/`GID`, names `JHUB_HOME_DIR`/`JHUB_SHARED_DIR` in its
  refusals), the smoke test's `-e JHUB_SHARED_GROUP`/`GID`, oauthenticator's
  own environment variables (`OPENID_PROVIDER_URL`, `OAUTH_*`). A renamed setting
  breaks existing `.env` files.
- **`settings.py`'s output names**: `preflight.sh`, `smoke-test.sh`,
  `install-cert-hooks.sh`, and the `eval` lines in `docs/setup.md` and
  `docs/users.md`.
- **The public address** (derived in `compose.yaml`): the logins' return
  addresses, registered with the university.
- **Entry-point names** `cas` and `user-env` (`hub/pyproject.toml`) ↔
  `jupyterhub_config.py`.
- **The environment folders** `~/.jupyter-envs/<name>` and
  `<name>.partial` (`spawner.py`): `docs/user-guide.md`, `docs/storage.md`,
  README, `docs/operations.md`, the notes in the Dockerfile and
  `jupyterhub_config.py`, the smoke test, and users' existing folders.
- **The basic environment's path** `/opt/jupyterhub/venv` (the Dockerfile's
  `HUB_VENV`, spelled again in its exec-form lines): `docs/user-guide.md`,
  the smoke test, the *Prior art* paths above.
- **Image names** (`JHUB_IMAGE`): the real hub's default in `compose.yaml`,
  the test instance's own in `examples/test.env.example`; going live
  (`docs/setup.md`, section 7, which `docs/migration.md` follows) and
  updates (`docs/operations.md`) promote a tested image from one to the
  other, updates keeping the outgoing one as `qinglab-jhub:previous`; the
  checks after a host upgrade run the real hub's image on the test instance,
  and the clean-up names all three (`docs/operations.md`); the README's
  "How it works", "Maintenance" and "Updates and moves" describe them; the smoke test's
  throwaway containers run the instance's image.
- **The old data's view** `/mnt/old/home`, `/mnt/old/shared`: the
  `compose.local.yaml` in `docs/migration.md` ↔ `docs/user-guide.md`.

## Running the project's code in isolation

Most of the code needs JupyterHub, so it runs only in the image.
`compare_head.py` (with `python`, `src` and `package` above) works for the
modules that use only the standard library: `qinglab_jhub` and
`qinglab_jhub.accounts`. For the rest, build the last commit's image from
`compare_head.py --unpack-to <dir>`:
`docker build -t qinglab-jhub:old -f <dir>/docker/Dockerfile <dir>`.

## Tests

- **What earns a check**: a behaviour the documents promise that a person
  relies on — who can log in and with which rights, a refusal that protects
  data and the message reaching the person, ownership and permissions of
  homes and the shared folder, which environment a server runs from, the
  certificate reload, the shared-folder rules. Not wording, constants or how
  the code is arranged.
- **The suite**: `scripts/smoke-test.sh .env.test`, against the test
  instance (from `examples/test.env.example`: test login, 127.0.0.1,
  throwaway folders, its own image name). About 4 minutes. It recreates that
  instance once. Its throwaway containers mount scratch folders, and one
  mounts the test instance's shared and site folders read-only. Reviewers
  read it and never run it.
- **On the old code**: build `qinglab-jhub:old` (above), then
  `JHUB_IMAGE=qinglab-jhub:old docker compose --env-file .env.test up -d`
  (the shell's value overrides the env file's) and run the new
  `smoke-test.sh` with `JHUB_IMAGE=qinglab-jhub:old` set the same way. A
  check that claims a fix must FAIL there, on its own line; a check that
  guards behaviour the old code already has is named a guard. Afterwards:
  `docker compose --env-file .env.test up -d`.
- **What a test may write**: the test instance's throwaway folders and its
  own scratch folder, and it removes only what it created.

## Pages

None: the project has no pages of its own; JupyterHub's are upstream's.

## Review

Rounds as the `review-round` skill says. Before any push, the outgoing
commits are searched for this server's host names, institution names and
login addresses, user names, emails, IP addresses and keys (principle 8).

## Not a finding here

- Users seeing each other's processes, command lines (the marimo launcher's
  token) or local ports, and admins opening users' servers: users are
  trusted (principle 6), and the user guide says so.
- Kernels on Unix sockets, with ipykernel's one remaining receive-only TCP
  pipe; one venv for the hub and the basic environment; the CAS plugin
  serving `/login` and `/logout` (as oauthenticator serves `/logout`), and
  landing on the hub's start page after a CAS login (documented; CAS is the
  fallback).
- The CAS plugin checking its own two required settings, although
  `jupyterhub_config.py` already refuses them empty: the class's own
  contract, not a copy of the settings check.
- Retired lines in `blocked_users` beside the exact role lists: JupyterHub's
  own way for former users.
- The image build needing network access.
- A case that needs the container's files, or the hub's database, edited by
  hand.
- A `<name>.partial` folder left by an interrupted copy: nothing deletes in
  homes (principle 1); the server says what to do (principle 2).

## Off limits

`.env` and every `.env.*` except `.env.example`; any `users.txt`; the home,
shared and site folders of every instance, the test instance's included;
an older hub's data folders; `/etc/letsencrypt`; `compose.local.yaml`;
`.git`. Reviewers start, stop and enter no container; reading an image's
files with `docker run --rm` is allowed.

## Releases

None yet: no tags, no changelog, and no review records in the repository.
Findings live in the code and documents they changed. The package version is
in `hub/pyproject.toml`. Open work is reported to the person; a server's own
migration plan, which names the site, lives outside the repository.

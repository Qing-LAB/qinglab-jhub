# Running the hub

Commands below run in the repository folder. Without `--env-file`,
`docker compose` acts on the real hub (`.env`); with `--env-file .env.test`,
on the test instance.

## What a restart does

All users run inside one container. Restarting or recreating it ends
everyone's running processes, including long jobs in terminals. Announce
restarts. A certificate renewal does **not** restart the container: only the
proxy reloads, and running jobs keep going.

| Action | Running jobs |
|---|---|
| Certificate renewal (deploy hook) | keep running |
| `docker compose restart`, `up -d` after a change, `up -d --force-recreate` after editing `users.txt`, a host reboot | stopped |

## Add or remove a user

Edit `users.txt`, check it, then recreate the container:
[users.md](users.md).

## Update the software

The test instance has its own image name (`qinglab-jhub:test`), so a new
build never reaches the real hub until its test has passed.

1. Change versions in `docker/Dockerfile` (`ARG` lines at the top).
2. Build and test it on the test instance:
   ```bash
   docker compose --env-file .env.test build
   docker compose --env-file .env.test up -d
   scripts/smoke-test.sh .env.test
   ```
   If the test fails, the real hub keeps its image. The smoke test's FAIL
   lines say what failed, and the test instance's log says why
   (`docker compose --env-file .env.test logs hub`). Put the old `ARG` lines
   back, or try other versions, and test again. If the image that failed
   had a newer JupyterHub, its first start may have upgraded the test
   instance's database and kept a copy of it as it was: put that copy back
   first (step 4, the test instance's commands).
3. When the test passes, at a quiet time (this stops running jobs: announce
   it), snapshot the folders (docs/storage.md, "Snapshots and backups").
   Then keep the real hub's current image as `qinglab-jhub:previous`, give
   the tested image the real hub's name, and start it:
   ```bash
   docker tag qinglab-jhub:latest qinglab-jhub:previous   # the way back
   docker tag qinglab-jhub:test qinglab-jhub:latest
   docker compose up -d
   docker compose logs -f hub   # until "JupyterHub is now running" (or a refusal); then Ctrl-C
   ```
   Then log in once: the test instance tested only its test login, not the
   real one.
4. To go back to the previous image: a new JupyterHub may upgrade the hub's
   database at its first start. It then keeps a copy of the database as it
   was, `jupyterhub.sqlite.<date-time>`, and an older JupyterHub refuses the
   upgraded one. So stop the hub, put that copy back if the update made one,
   and start the previous image:
   ```bash
   docker compose stop
   eval "$(scripts/settings.py | grep -E '^JHUB_SITE_DIR=')"
   sudo ls -l "$JHUB_SITE_DIR/state"   # the earliest jupyterhub.sqlite.<date-time> from the update's time is the database before it; a failed start can add more
   sudo cp -p "$JHUB_SITE_DIR/state/jupyterhub.sqlite.<date-time>" "$JHUB_SITE_DIR/state/jupyterhub.sqlite"   # only if there is one
   docker tag qinglab-jhub:previous qinglab-jhub:latest
   docker compose up -d
   ```
   The hub's own records since the update (logins, tokens, new named
   servers) go back with the database; users' files don't change. The same
   holds for the test instance: before running an older image on it, put its
   copy back:
   ```bash
   docker compose --env-file .env.test stop
   eval "$(scripts/settings.py .env.test | grep -E '^JHUB_SITE_DIR=')"
   sudo ls -l "$JHUB_SITE_DIR/state"   # as above: the earliest copy from the update's time
   sudo cp -p "$JHUB_SITE_DIR/state/jupyterhub.sqlite.<date-time>" "$JHUB_SITE_DIR/state/jupyterhub.sqlite"   # only if there is one
   ```
   No `docker tag` here: it would point the real hub's `latest` at the
   previous image. Then start the test instance as the step that sent you
   here says.
5. Default servers run the new basic environment at once. Users' own
   environments (`~/.jupyter-envs/<name>`, used by their named servers) keep
   their versions; users move them to the new ones when they choose
   (docs/user-guide.md, "After a server update"). After a JupyterHub major
   version change, ask everyone to do this.
6. Python environments (venvs) built on the image's Python
   (`/usr/bin/python3`), including copies of the basic environment, stop
   working when the image's Python version changes: announce it, and point
   users to docs/user-guide.md, "After a server update". Venvs built on a
   Python that uv installed in the home don't, nor do conda environments,
   which carry their own Python.

## After a host upgrade

Upgrading the host's operating system changes neither the image nor the
three folders, so nothing is rebuilt or copied. Snapshot the folders first
(docs/storage.md, "Snapshots and backups"), and announce the reboot: it
stops everyone's jobs. Docker starts the hub again by itself, unless it
was stopped by hand before the upgrade: then `docker compose start`. Before
users return:

1. Check the hub: `docker compose ps -a` and its log ("Logs and status").
   - "Restarting", or "Up" for a second or two: the hub's start program
     refuses, and its log says why, again at each try. For example, a
     folder without its marker file: an empty folder where a filesystem
     (such as a ZFS dataset) should be mounted but isn't (docs/storage.md,
     "What the host must provide").
   - "Exited": Docker couldn't start it, and `docker compose start` prints
     why. Usually one of two things. A host folder doesn't exist, because
     the filesystem that holds it isn't mounted (Docker says "bind source
     path does not exist"). Or the host's NVIDIA driver or container toolkit
     doesn't work: `nvidia-smi` must run and show a CUDA version at least
     the image's (docs/setup.md, section 1).
2. `sudo scripts/preflight.sh` (certificate, port, GPU), and
   `sudo certbot renew --dry-run` (docs/setup.md, section 4).
3. Test the image the real hub runs, `qinglab-jhub:latest`, on the test
   instance: logins, servers, kernels and the GPU, end to end.
   `JHUB_IMAGE=qinglab-jhub:latest` in front of a command overrides, for that
   command only, the image name in `.env.test`, so the test instance runs the
   real hub's image and nothing is built. If the test instance last ran a
   newer JupyterHub than `latest` (an update that failed its test, or one
   you went back from with step 4 of "Update the software"), put its
   database copy back first ("Update the software", step 4, the test
   instance's commands): an older JupyterHub refuses an upgraded database.
   ```bash
   JHUB_IMAGE=qinglab-jhub:latest docker compose --env-file .env.test up -d
   JHUB_IMAGE=qinglab-jhub:latest scripts/smoke-test.sh .env.test
   docker compose --env-file .env.test down
   ```

## Clean up Docker leftovers

Builds and updates leave images and build cache behind: earlier test
images, which lose their name at the next build, the image kept as
`qinglab-jhub:previous` at an update, and the build cache (saved build
steps that make the next build faster). None of it holds data.
`docker system df` shows what Docker uses. Once an update has proven
itself (until then, `previous` is the way back):

```bash
docker image ls qinglab-jhub              # this project's named images
docker image rm qinglab-jhub:previous     # the way back, no longer needed
docker image prune                        # every project's images without a name that no container uses
docker builder prune -a                   # all build cache no build is using; the next build only takes longer
```

Keep `latest` and `test`, the names the real hub and the test instance run.
When an image has several names, `docker image rm` removes the name even
while a container runs from it, and the next `docker compose up` then
builds a new, untested image.

When testing is over for a while, `docker compose --env-file .env.test down`
removes the test instance's container and network; its folders stay.

On a server that runs other Docker projects, use only the commands above,
and run `docker image prune` only when no other project needs its unnamed
images as a way back. `docker system prune` also removes every stopped
container, those of other projects included; `docker volume prune` and
`docker system prune --volumes` remove Docker volumes (storage Docker keeps
in its own folder) that no container uses, which can hold other projects'
data. This project uses no Docker volumes: its data is in the host folders.

An older hub's container is removed only at the end of a migration, after
checking what its users saved inside it (docs/migration.md, step 12).

## Certificates

Login needs HTTPS, so an expired certificate means nobody can log in.
Getting it, keeping it renewed and checking it: docs/setup.md, section 4.

## Login client secret

The client ID and secret are in `.env` (docs/setup.md, section 5). If the
university's login team issues a new secret, edit `.env`, then run
`docker compose up -d`. That recreates the container, which stops running
jobs, so announce it.

## Logs and status

```bash
docker compose ps
docker compose logs --tail 200 hub
docker compose exec hub nvidia-smi
```

Docker keeps about the last 100 MB of the hub's log, compressed, and drops
older lines (its `local` log driver, which `compose.yaml` selects). The log
starts over when the container is recreated, as at every update.

## Backups

What to back up, and snapshots: docs/storage.md, "Snapshots and backups".

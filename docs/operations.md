# Running the hub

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
3. When the test passes, keep the real hub's current image as
   `qinglab-jhub:previous`, give the tested image the real hub's name and
   start it, at a quiet time:
   ```bash
   docker tag qinglab-jhub:latest qinglab-jhub:previous   # the way back
   docker tag qinglab-jhub:test qinglab-jhub:latest
   docker compose up -d
   ```
   To go back, `docker tag qinglab-jhub:previous qinglab-jhub:latest`, then
   `docker compose up -d`. If the test fails, the real hub keeps its image;
   put the `ARG` lines back until the update works.
4. Default servers run the new basic environment at once. Users' own
   environments (`~/.jupyter-envs/<name>`, used by their named servers) keep
   their versions; users move them to the new ones when they choose
   (docs/user-guide.md, "After a server update"). After a JupyterHub major
   version change, ask everyone to do this.
5. Venvs built on the image's Python (`/usr/bin/python3`), including copies
   of the basic environment, stop working when the image's Python version
   changes: announce it, and point users to docs/user-guide.md, "After a
   server update". Venvs built on a Python that uv installed in the home
   don't.

## After a host upgrade

Upgrading the host's operating system changes neither the image nor the
three folders, so nothing is rebuilt or copied. Snapshot the folders first
(docs/storage.md, "Snapshots and backups"), and announce the reboot: it
stops everyone's jobs. Docker starts the hub again by itself, unless it
was stopped by hand before the upgrade: then `docker compose start`. Before
users return:

1. Check the hub: `docker compose ps -a` and its log ("Logs and status").
   - "Restarting", or "Up" for a second or two: the start refuses, and its
     log says why, again at each try. For example, a folder that exists but
     without its marker file: an empty mount point whose dataset isn't
     mounted (docs/storage.md, "What the host must provide").
   - "Exited": Docker couldn't start it, and `docker compose start` prints
     why. Usually a folder that doesn't exist, because the dataset that
     holds it isn't mounted ("bind source path does not exist"), or the
     host's NVIDIA driver and container toolkit (docs/setup.md, section 1:
     `nvidia-smi` must work and show a CUDA version at least the image's).
2. `sudo scripts/preflight.sh` (certificate, port, GPU), and
   `sudo certbot renew --dry-run` (docs/setup.md, section 4).
3. Test the image the real hub runs, `qinglab-jhub:latest`, on the test
   instance: logins, servers, kernels and the GPU, end to end. A value set
   in the shell overrides the env file's, so nothing is built:
   ```bash
   JHUB_IMAGE=qinglab-jhub:latest docker compose --env-file .env.test up -d
   JHUB_IMAGE=qinglab-jhub:latest scripts/smoke-test.sh .env.test
   docker compose --env-file .env.test down
   ```

## Clean up Docker leftovers

Builds and updates leave images and build cache behind: earlier test
images, which lose their name at the next build, the image kept as
`qinglab-jhub:previous` at an update, and the build cache. None of it holds
data. `docker system df` shows what Docker uses. Once an update has proven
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

On a server that runs other Docker projects, use only these, and run
`docker image prune` only when no other project needs its unnamed images
as a way back. `docker system prune` also removes every stopped container, those of other
projects included; `docker volume prune` and `docker system prune --volumes`
remove volumes no container uses, which can hold other projects' data. This
project has no Docker volumes.

An older hub's container is removed only at the end of a migration, after
checking what its users saved inside it (docs/migration.md, step 12).

## Certificates

Login needs HTTPS, so an expired certificate means nobody can log in.
Getting it, keeping it renewed and checking it: docs/setup.md, section 4.

## Login client secret

The client ID and secret are in `.env` (docs/setup.md, section 5). If the
SSO team issues a new secret, edit `.env`, then run `docker compose up -d`.
That recreates the hub, which stops running jobs, so announce it.

## Logs and status

```bash
docker compose ps
docker compose logs --tail 200 hub
docker compose exec hub nvidia-smi
```

## Backups

What to back up, and snapshots: docs/storage.md, "Snapshots and backups".

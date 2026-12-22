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
3. When the test passes, give the tested image the real hub's name and
   start it, at a quiet time:
   ```bash
   docker tag qinglab-jhub:test qinglab-jhub:latest
   docker compose up -d
   ```
   If the test fails, the real hub keeps its image; put the `ARG` lines back
   until the update works.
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

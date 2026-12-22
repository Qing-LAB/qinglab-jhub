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

Edit `$JHUB_SITE_DIR/users.txt`, check it, then recreate the container.
Full procedure with examples: [users.md](users.md).

## Update the software

1. Change versions in `docker/Dockerfile` (`ARG` lines at the top).
2. `docker compose build`. Then test the new image on a test instance first:
   `docker compose --env-file .env.test up -d` and `scripts/smoke-test.sh .env.test`.
3. When the test passes, `docker compose up -d` at a quiet time.
4. Default servers run the new basic environment at once. Users' own
   environments (`~/.jupyter-envs/<name>`, used by their named servers) keep
   their versions; users move them to the new ones when they choose
   (docs/user-guide.md, "After a server update"). After a JupyterHub major
   version change, ask everyone to do this.
5. Venvs built on the image's Python (`/usr/bin/python3`), including copies
   of the basic environment, may need recreating after a Python change.
   Venvs built on a Python that uv installed in the home don't.

## Certificates

Login needs HTTPS, so an expired certificate means nobody can log in. The hub
reads `/etc/letsencrypt/live/$TLS_CERT_NAME/` directly.

- Check the renewal setup with `sudo certbot renew --dry-run`.
- Check the expiry date with `scripts/preflight.sh`.
- Each renewal reloads only the proxy, through the deploy hook.

## Login client secret

The client ID and secret are in `.env` (mode 600) and nowhere else. If the
SSO team issues a new secret, edit `.env`, then run `docker compose up -d`.
That restarts the hub, which stops running jobs, so announce it.

## Logs and status

```bash
docker compose ps
docker compose logs --tail 200 hub
docker compose exec hub nvidia-smi
```

## Backups

Back up `JHUB_HOME_DIR`, `JHUB_SHARED_DIR` and `JHUB_SITE_DIR`. The image can
always be rebuilt from this repository, so it needs no backup.

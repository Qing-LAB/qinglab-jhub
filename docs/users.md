# Managing users

Adding someone means one line in `users.txt` on the server, then recreating
the container. Nothing is needed per user at the university, on the host or
in Docker. `users.txt` is the only list: JupyterHub applies it at every start
(who can log in, who is admin, who is retired). Adding or removing users on
the hub's admin page doesn't change who can log in.

## What is and isn't involved

| Where | Per user? | Why |
|---|---|---|
| `$JHUB_SITE_DIR/users.txt` | **Yes**: one line | It is the list of who may log in, and the uid their files belong to |
| Recreating the container | **Yes** | Accounts and the lists are loaded when the container starts |
| University login registration | No | The hub is registered once. Anyone with a university account can prove who they are; `users.txt` decides who gets in |
| A Linux account on the host, SSH, `sudo` | No | Users exist only inside the container. They get the hub, not the server |
| Their home folder | No | Created private (`750`) at the next start, with the link `shared -> /mnt/shared` |
| Shared folder and GPU access | No | Every account joins the shared group; the GPU is shared |
| Certificate, firewall, compose files | No | Nothing is per user |

## The file

```
# username  uid   [admin | retired]
alice       1000  admin
bob         1005
jdoe12      1006
carol       1001  retired
dave        1002  retired
```

- **username**: exactly the login name the university returns, in lower
  case.
- **uid**: the number that owns the person's files. For an existing home it
  must match the current owner (`stat -c %u <home>`). For someone new, pick a
  number that has never been used. A retired uid still owns old files, so
  giving it to someone new would hand them those files.
- **admin**: optional; the person can manage the hub from its admin page.
- **retired**: a former user. They can't log in, and JupyterHub revokes their
  roles and tokens. The line keeps their uid reserved: the file refuses a
  uid that appears twice.

Check the file after every edit. This uses the hub's own reader, so it shows
exactly what the next start will apply, and the next free uid:
```bash
docker compose exec hub /opt/jupyterhub/venv/bin/python -m qinglab_jhub.accounts
```

## Add a user

Example: a new student with the login name `jdoe12`.

1. Add the line, with the next free uid (the check above shows it):
   ```bash
   sudo nano "$JHUB_SITE_DIR/users.txt"      # add: jdoe12  1006
   ```
2. Check the file (above).
3. Apply it, at a quiet time. This stops everyone's running sessions and
   jobs, because all users share one container, so announce it first:
   ```bash
   docker compose up -d --force-recreate
   ```
4. Send them the hub's address and [user-guide.md](user-guide.md).

If they need existing data, put it in the shared folder. If it must go in
their home, copy it there and give it their uid:
```bash
sudo cp -a /path/to/data "$JHUB_HOME_DIR/jdoe12/"
sudo chown -R 1006:1006 "$JHUB_HOME_DIR/jdoe12/data"
```

## Make someone an administrator

Add `admin` to their line (`jdoe12 1006 admin`), check the file, then
`docker compose up -d --force-recreate`. Removing `admin` from the line
takes the rights away the same way. The first admin listed also owns the top
of the shared folder, so they can tidy up its top-level folders.

## Remove a user

1. Change their line to `retired` (`jdoe12 1006 retired`), and check the file.
2. Recreate the container: `docker compose up -d --force-recreate`. Their
   account is no longer created in it, they can't log in, and their tokens
   stop working. This stops running jobs too.

   Deleting the line also ends their access at the next start, sessions and
   tokens included, but frees their uid to be given to someone new by
   mistake. Keep the `retired` line.
3. Their home is not deleted. Archive it whenever you like, for example by
   moving it into an archive folder on the same filesystem; a rename copies
   nothing. Files they left in the shared folder keep their uid as owner.

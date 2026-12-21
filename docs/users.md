# Managing users

Adding someone means one line in `users.txt` on the server and a hub
restart. Nothing is needed per user at the university, on the host or in
Docker.

## What is and isn't involved

| Where | Per user? | Why |
|---|---|---|
| `$JHUB_SITE_DIR/users.txt` | **Yes**: one line | It is the list of who may log in, and the uid their files belong to |
| Hub restart | **Yes** | Accounts and the allow-list are loaded when the hub starts |
| University login registration | No | The hub is registered once. Anyone with a university account can prove who they are; `users.txt` decides who gets in |
| A Linux account on the host, SSH, `sudo` | No | Users exist only inside the container. They get the hub, not the server |
| Their home folder | No | Created private (`750`) at the next start, with the link `shared -> /mnt/shared` |
| Shared folder and GPU access | No | Every account joins the shared group; the GPU is shared |
| Certificate, firewall, compose files | No | Nothing is per user |

## The file

```
# username  uid   [admin]
alice       1000  admin
bob         1005
jdoe12      1006
# retired, never reuse: 1001 1002 1003 1004
```

- **username**: exactly the login name the university returns, in lower
  case.
- **uid**: the number that owns the person's files. For an existing home it
  must match the current owner (`stat -c %u <home>`). For someone new, pick a
  number that has never been used. A retired uid still owns old files, so
  giving it to someone new would hand them those files.
- **admin**: optional; the person can manage the hub from its admin page.
- Keep retired uids in a comment, as above, so nobody reuses them by accident.

## Add a user

Example: a new student with the login name `jdoe12`.

1. Find the next free uid: the highest uid in the file, including the retired
   ones, plus one:
   ```bash
   grep -oE '\b1[0-9]{3,}\b' "$JHUB_SITE_DIR/users.txt" | sort -n | tail -1
   ```
2. Add the line:
   ```bash
   sudo nano "$JHUB_SITE_DIR/users.txt"      # add: jdoe12  1006
   ```
3. Apply it, at a quiet time. This stops everyone's running sessions and
   jobs, because all users share one container, so announce it first:
   ```bash
   docker compose restart hub
   ```
4. Send them the hub's address and [user-guide.md](user-guide.md).

If they need existing data, put it in the shared folder. If it must go in
their home, copy it there and give it their uid:
```bash
sudo cp -a /path/to/data "$JHUB_HOME_DIR/jdoe12/"
sudo chown -R 1006:1006 "$JHUB_HOME_DIR/jdoe12/data"
```

## Make someone an administrator

Add `admin` to their line (`jdoe12 1006 admin`), then
`docker compose restart hub`. The first admin listed also owns the top of
the shared folder, so they can tidy up its top-level folders.

## Remove a user

1. Delete their line, and add their uid to the "retired" comment.
2. Recreate the container, so the account disappears from it as well:
   `docker compose up -d --force-recreate`. This stops running jobs too.
3. Their home is not deleted. Archive it whenever you like, for example by
   moving it into an archive folder on the same filesystem; a rename copies
   nothing. Files they left in the shared folder keep their uid as owner.

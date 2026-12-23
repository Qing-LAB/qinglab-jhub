# Managing users

Adding someone means one line in `users.txt` on the server, then recreating
the container. Nothing is needed per user at the university, on the host or
in Docker. `users.txt` is the only list: JupyterHub applies it at every start
(who can log in, who is admin, who is retired). A user added on the hub's
admin page can't log in; one deleted there is shut out only until the next
start.

Commands below assume the repository folder as the working directory, and
the folders from `.env` in your shell (docs/setup.md, section 2):

```bash
eval "$(scripts/settings.py | grep -E '^JHUB_(HOME|SHARED|SITE)_DIR=')"
```

## What is and isn't involved

| Where | Per user? | Why |
|---|---|---|
| `$JHUB_SITE_DIR/users.txt` | **Yes**: one line | It is the list of who may log in, and the uid their files belong to |
| Recreating the container | **Yes** | Accounts and the lists are loaded when the container starts |
| University login registration | No | The hub is registered once. Anyone with a university account can prove who they are; `users.txt` decides who gets in |
| A Linux account on the host, SSH, `sudo` | No | Users exist only inside the container. They get the hub, not the server |
| Their home folder | No | Created at the next start (docs/storage.md, "Owners and modes the hub sets") |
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
  case. It can't be the name of a system account in the image (such as
  `daemon` or `mail`).
- **uid**: the number that owns the person's files, kept for good. It is
  1000 or higher, used once in the file (retired lines included), and not
  the number of another group in the container, in particular not the
  shared group's (`JHUB_SHARED_GID`). A retired uid still
  owns old files, so giving it to someone new would hand them those files.
  Someone coming from an older hub keeps the uid that owns their old files
  (docs/migration.md).
- **admin**: at least one line has it. The person manages the hub from its
  admin page. That includes opening any user's server, and so their files,
  as an administrator can on any shared machine. The first admin listed also
  owns the top of the shared folder (docs/storage.md); to hand it to another
  admin, put their line first.
- **retired**: a former user. They can't log in, and JupyterHub revokes their
  roles and tokens. The line keeps their uid reserved.

Check the file after every edit. This reads it with the hub's own reader,
checks the format and the rules above that concern the file itself, and
shows the next free uid (one not used in the file or on the host):

```bash
PYTHONPATH=hub python3 -B -m qinglab_jhub.accounts "$JHUB_SITE_DIR/users.txt"
```

Every account also joins the shared group, set in `.env` as
`JHUB_SHARED_GROUP` and `JHUB_SHARED_GID`: a name and a number the image
doesn't have yet (not `users`, whose number is 100), and a number no line
uses as its uid.

The start program also checks names and uids against the container's own
accounts and groups, and each existing home's owner. If one clashes, the
hub refuses to start and says what to change and where.

### Apply a change

At a quiet time: recreating the container stops everyone's running sessions
and jobs, because all users share one container, so announce it first. Then
follow the hub's log until it runs; a refusal is the last line, and the hub
keeps restarting until it is fixed:

```bash
docker compose up -d --force-recreate
docker compose logs -f hub   # until "JupyterHub is now running" (or a refusal); then Ctrl-C
```

## Add a user

Example: a new student with the login name `jdoe12`.

1. Add the line, with the next free uid (the check above shows it):
   ```bash
   sudo nano "$JHUB_SITE_DIR/users.txt"      # add: jdoe12  1006
   ```
2. Check the file (above).
3. Apply it ("Apply a change", above).
4. Send them the hub's address and [user-guide.md](user-guide.md).

If they need existing data, put it in the shared folder and give it the
shared group (as in docs/migration.md, step 10). If it must go in their home,
copy it there and give it their uid:
```bash
sudo cp -a /path/to/data "$JHUB_HOME_DIR/jdoe12/"
sudo chown -R 1006:1006 "$JHUB_HOME_DIR/jdoe12/data"
```

## Make someone an administrator

Add `admin` to their line (`jdoe12 1006 admin`), check the file, and apply
it ("Apply a change"). Removing `admin` from the line takes the rights away
the same way.

## Remove a user

1. Change their line to `retired` (`jdoe12 1006 retired`), and check the file.
2. Apply it ("Apply a change"). Their account is no longer created in the
   container, they can't log in, and their tokens stop working.

   Deleting the line also ends their access at the next start, sessions and
   tokens included, but frees their uid to be given to someone new by
   mistake. Keep the `retired` line.
3. Their home is not deleted. Archive it whenever you like, for example by
   moving it into an archive folder on the same filesystem; a rename copies
   nothing. Files they left in the shared folder keep their uid as owner.

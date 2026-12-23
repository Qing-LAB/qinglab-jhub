# Storage assumptions

qinglab-jhub keeps no data inside Docker. Everything users create lives in
three host folders, which the container mounts. These assumptions are what
make the container safe to rebuild, update or replace.

## The three folders

| Setting in .env | In the container | Contents | Marker file |
|---|---|---|---|
| `JHUB_HOME_DIR` | `/home` | One folder per user, named after the login name | `.qinglab-jhub-home` |
| `JHUB_SHARED_DIR` | `/mnt/shared` | Shared work | `.qinglab-jhub-shared` |
| `JHUB_SITE_DIR` | `/srv/jhub` | `users.txt` and the hub's `state/` (its database, cookie secret and token keys) | (`users.txt` itself) |

## What the host must provide

1. **A real, persistent filesystem with POSIX owners and permissions.** ZFS
   is recommended, for its snapshots, its compression and `zfs send`, which
   copies a snapshot to another disk or server for a backup. A ZFS
   filesystem is called a dataset. ext4, XFS and similar work too. ACLs
   aren't needed.
2. **Mounted before the container starts.** On a typical ZFS system, datasets
   are mounted early in boot (`zfs-mount.service`, before Docker), so this
   holds. To make Docker wait explicitly, add a drop-in (a small settings
   file that adds to Docker's service):
   `sudo systemctl edit docker`, then under `[Unit]` add
   `RequiresMountsFor=<the three paths>`.
3. **Marker files in place.** The container refuses to start if either marker
   is missing. That's how it avoids creating empty homes, or writing shared
   work, on the wrong disk when a dataset isn't mounted. Compose also refuses
   to create missing folders (`create_host_path: false`). Create the markers
   once (docs/setup.md, section 2).
4. **Numeric owners.** Files are owned by uid, not by name, and each person
   keeps one uid for good (docs/users.md). The start program never changes
   the owner of an existing home; if it differs from the uid in `users.txt`,
   it refuses to start, naming the home and both numbers. The usual cause
   is a wrong uid in `users.txt`. A new, empty home made on the host
   (item 5) is given to its person before their first start:
   `sudo chown <uid>:<uid>` and `sudo chmod 750` on it.
5. **Nested datasets are fine.** Docker's bind mounts (host folders mounted
   into the container) include filesystems mounted below them (for example
   one dataset per user), as long as they're mounted before the container
   starts. A dataset made for a new user is an existing home to the start
   program (item 4), so it gets no files from `/etc/skel` and no `~/shared`
   link (docs/user-guide.md, "Your files", says how to make it).
6. **`fs.protected_regular = 2`**, Ubuntu's default (`sudo sysctl
   fs.protected_regular` shows it). It is what keeps files placed directly
   at the top of the shared folder as docs/user-guide.md, "Your files",
   describes.

## Owners and modes the hub sets

The container's start program sets exactly these, and nothing else in the
three folders:

- **New homes**: owned by the account, mode `750`, from `/etc/skel`, with
  the link `shared -> /mnt/shared`. The start program never writes into an
  existing home.
- **The top of the shared folder**, at every start, and nothing inside it:
  owner = the first account marked `admin` in `users.txt`, group = the
  shared group (`JHUB_SHARED_GROUP`, `JHUB_SHARED_GID`), mode `3775`. The
  setgid bit makes new entries join the group; the sticky bit lets only an
  entry's creator, or the folder's owner, rename or delete it. What this
  means for users: docs/user-guide.md, "Your files".
- **The hub's `state/` folder**: mode `700`, at every start.

Users' own servers write in their homes as themselves. A named server keeps
its environment in the home, as `~/.jupyter-envs/<name>` (about 360 MB
each); its first start copies the image's basic environment there
(docs/user-guide.md).

## Snapshots and backups

- Back up the three folders; `.env`, which holds the login client secret
  (without it, ask the university's login team for a new secret);
  `compose.local.yaml` if the site has one; and any changes you made to
  this repository that aren't pushed anywhere, such as new versions in the
  Dockerfile. The image and the container can always be rebuilt from the
  repository, so they need no backup.
- If the three folders are on one dataset, one snapshot captures all of them
  at the same moment.
- Snapshot before every change to the hub (rebuild, migration, user changes):
  ```bash
  sudo zfs snapshot <dataset>@<name>    # add -r if the homes are datasets of their own ("What the host must provide", item 5): without it they are left out
  ```
- Remove a snapshot once the change it guarded has proven itself and the
  data is backed up off the server; until then it is the way back. A
  snapshot takes no space at first and grows as the data changes. To see
  those of the hub's dataset and the datasets inside it, with the space
  each one alone would free (`used`):
  ```bash
  zfs list -r -t snapshot -o name,used,creation -s creation <dataset>
  ```
  `zfs destroy` deletes without asking, and a name without `@` is a whole
  dataset with its data. So name exactly one snapshot, with its `@`, read
  the dry run first, and give `zfs destroy` neither `-r` nor `-R`, which
  also reach the snapshots of child datasets, and clones (writable copies
  made from a snapshot). A snapshot made with `-r` is one snapshot per
  dataset: the list above shows each, and each is removed this way:
  ```bash
  zfs holds <dataset>@<name>               # a hold blocks removal; release only one you placed: sudo zfs release <tag> <dataset>@<name>
  sudo zfs destroy -nv <dataset>@<name>    # dry run: lists what would be removed
  sudo zfs destroy <dataset>@<name>
  ```
  If Docker keeps its images on ZFS (`docker info` shows `Storage Driver:
  zfs`), its dataset holds many snapshots and clones of its own: the
  layers of its images and containers. Leave them to Docker; they go when
  Docker removes those images and containers (docs/operations.md, "Clean
  up Docker leftovers").

## Moving to another server

Stop the hub on the old server first (`docker compose stop` in the
repository folder; it stays stopped across reboots), so that the copy is
complete and the hub's database is copied at rest. Then copy the three
folders as root, with tools that keep numeric owners: `zfs send` of a
snapshot taken after the stop, piped to `zfs receive`, or
`sudo rsync -aHAX --numeric-ids`. If the homes are datasets of their own
("What the host must provide", item 5), take the snapshot with
`zfs snapshot -r` and send it with `zfs send -R`, which also sends the
datasets inside it, with their settings, such as where each is mounted; a
plain `zfs send` leaves them out, and the homes arrive empty. rsync keeps
the owners only if the receiving end runs as root too: copy over ssh as
root on the new server, or add `--rsync-path='sudo rsync'` where sudo there
needs no password. `users.txt` and the hub's state come with the site
folder. Restore `.env` (and
`compose.local.yaml`) from the backup, changing only what differs on the
new server, such as the folders' paths. Then set up the new server as
docs/setup.md says, sections 1 and 4 (and 5 if the hub's address changes),
and go live through the test in section 7; the folders, markers and
`users.txt` came with the copy.

A server lost to a failure is set up the same way, with the three folders
restored from the backup by the same tools, and `.env` from the backup.

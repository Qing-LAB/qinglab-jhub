# Storage assumptions

qinglab-jhub keeps no data inside Docker. Everything users create lives in
three host folders, which the container mounts. These assumptions are what
make the container safe to rebuild, update or replace.

## The three folders

| Setting in .env | In the container | Contents | Marker file |
|---|---|---|---|
| `JHUB_HOME_DIR` | `/home` | One folder per user, named after the login name | `.qinglab-jhub-home` |
| `JHUB_SHARED_DIR` | `/mnt/shared` | Shared work | `.qinglab-jhub-shared` |
| `JHUB_SITE_DIR` | `/srv/jhub` | `users.txt` and the hub's `state/` | (`users.txt` itself) |

## What the host must provide

1. **A real, persistent filesystem with POSIX owners and permissions.** ZFS
   is recommended for its snapshots, `zfs send` backups and compression, but
   ext4, XFS and similar work too. ACLs aren't needed.
2. **Mounted before the container starts.** On a typical ZFS system, datasets
   are mounted early in boot (`zfs-mount.service`, before Docker), so this
   holds. To make Docker wait explicitly, add a drop-in:
   `sudo systemctl edit docker`, then under `[Unit]` add
   `RequiresMountsFor=<the three paths>`.
3. **Marker files in place.** The container refuses to start if either marker
   is missing. That's how it avoids creating empty homes, or writing shared
   work, on the wrong disk when a dataset isn't mounted. Compose also refuses
   to create missing folders (`create_host_path: false`). Create the markers once:
   ```bash
   sudo touch "$JHUB_HOME_DIR/.qinglab-jhub-home" "$JHUB_SHARED_DIR/.qinglab-jhub-shared"
   ```
4. **Numeric owners that match `users.txt`.** Files are owned by uid, not by
   name. Each account in `users.txt` must use the uid that owns its home. The
   container never changes the owner of an existing home; a mismatch shows up
   as a warning in the hub log.
5. **Nested datasets are fine.** Docker bind mounts include filesystems
   mounted below them (for example one dataset per user), as long as they're
   mounted before the container starts.

## Permissions

- Homes: `750`, private to each user. The container creates `750` homes for
  new accounts and leaves existing ones as they are.
- Homes the hub creates get a link `shared -> /mnt/shared`. The hub never
  writes into an existing home.
- A user's named server keeps its environment in the home, as
  `~/.jupyter-envs/<name>` (about 350 MB each). Its first start copies the
  image's basic environment there, working as that user (docs/user-guide.md).
- Shared folder: the hub sets its top at every start (docs/setup.md, section
  6): owner = the first admin in `users.txt`, group = the shared group, mode
  `3775`. It never changes anything inside.
- Content that existed before keeps its old group and mode. To let everyone edit an existing
  folder, decide it once and run, after a snapshot:
  ```bash
  sudo chgrp -R <gid> <folder>
  sudo chmod -R g+rwX <folder>
  sudo find <folder> -type d -exec chmod g+s {} +
  ```
  This also makes files that were private to their owner readable by the
  group, so check with the owner first.

## Snapshots and backups

- Back up the three folders. The image and the container can always be
  rebuilt from this repository, so they need no backup.
- If the three folders are on one dataset, one snapshot captures all of them
  at the same moment.
- Snapshot before every change to the hub (rebuild, migration, user changes).

## Moving to another server

Copy the three folders with tools that keep numeric owners: `zfs send | zfs
receive`, or `rsync -aHAX --numeric-ids`. Then set up `.env` and
`users.txt` on the new server, and keep the same uids.

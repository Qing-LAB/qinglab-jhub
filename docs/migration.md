# Moving from an older hub

The old data is never changed. The new hub gets new, empty folders. The old
folders stay where they are, untouched, and the new hub shows them
read-only, so each person copies over what they still need. Nothing decides
automatically where old data belongs: the people who own it do, following
the user guide (step 10).

1. **Snapshot first.** Snapshot the datasets that hold the old homes and the
   old shared data (for example `zfs snapshot pool/data@pre-qinglab-jhub`).
2. **Give the new hub its own folders.** Follow docs/setup.md from its
   start through section 4 (the settings, the host, the folders, the
   accounts, the certificate and its hook), with new, empty home, shared and
   site folders, never the old ones. A new ZFS
   dataset for them is best: its own snapshots, its own space. The old
   folders don't have the marker files, so the hub refuses to start on them
   by mistake.
3. **Keep each person's uid.** In `users.txt`, give each person who keeps
   using the hub the uid that owns their old files, so they can read them;
   list former users as `retired`, so their uids stay reserved
   (docs/users.md). To see the owners and modes:
   ```bash
   stat -c '%n  owner %u  group %g  mode %a' <old homes folder>/* <old shared folder>
   ```
   The view in step 6 keeps these owners and modes, as on the old server. A
   home at mode 755 is readable by everyone; a home whose group is someone
   else's uid, or the shared group's number, is readable by those people.
   Leave such a home out of the view (step 6) and copy its files over for
   its owner yourself, or tell its owner that others can read it.
4. **Register the login.** Request the client registration (docs/setup.md,
   section 5) for the same host name and port as the old hub, so users keep
   their bookmark.
5. **Test in parallel.** Run a test instance with `examples/test.env.example`
   (throwaway folders, test login, 127.0.0.1 only) while the old hub keeps
   running (docs/setup.md, section 7, up to going live).
6. **Show the old data read-only.** Create `compose.local.yaml` in the
   repository folder (git ignores it):
   ```yaml
   # The older hub's data, read-only, while people copy what they need.
   services:
     hub:
       volumes:
         - type: bind
           source: /path/to/old/homes
           target: /mnt/old/home
           read_only: true
         - type: bind
           source: /path/to/old/shared
           target: /mnt/old/shared
           read_only: true
         # To leave one old home out of the view (step 3), cover it with an
         # empty folder:
         # - type: tmpfs
         #   target: /mnt/old/home/<that home>
   ```
   and add it to `COMPOSE_FILE` in `.env` (`...:compose.local.yaml`). The old
   owners and modes apply in the view: each person reads their own old home,
   and other files as their modes allow (step 3). Files in the old shared
   folder that only its old group could read stay closed to the new group;
   the admin can copy those for the group (step 10).
7. **Check the settings.** Run `sudo scripts/preflight.sh` until the port is
   its only FAIL line: the old hub still uses the port.
8. **Switch over.** Stop the old container (don't remove it yet), then go
   live as docs/setup.md, section 7, ends: on the image the test passed,
   with the certificate hook run once.
9. **Check.** Each user logs in, gets a new, empty home, and finds their old
   files under `/mnt/old/home/<login name>`. A name not in `users.txt` must be
   refused.
10. **Everyone copies what they need**, following docs/user-guide.md, "Files
    from the older hub": their own work, the group's, data for everyone to
    read, and what not to copy.

    Copies belong to the person who made them. For data too large to copy, the
    admin can move it on the host once the new hub is settled and rollback is
    no longer needed. `mv` within one filesystem copies nothing and keeps the
    owner and modes; between two datasets (step 2) it copies, which takes the
    time and the space of a copy. A folder moved into the shared folder keeps
    its old group and modes; to let the group work in it, decide it with its
    owner (files private to them become readable and writable by the group),
    then, after a snapshot:
    ```bash
    sudo chgrp -R <JHUB_SHARED_GID> <folder>    # the number: the group exists only in the container
    sudo chmod -R g+rwX <folder>
    sudo find <folder> -type d -exec chmod g+s {} +
    ```
11. **Roll back if needed.** `docker compose down`, then start the old
    container again. The old folders were never changed, so it finds
    everything as it was. Files made in the new hub stay in the new folders.
12. **Finish.** When everyone has what they need, announce that the view
    closes (recreating the container also stops running jobs), remove
    `compose.local.yaml` from `COMPOSE_FILE` and recreate the container
    (`docker compose up -d`). The old folders stay on disk, with their
    snapshot, until the admin removes them by hand; the project never deletes
    them. Before removing the old container, check what it holds itself,
    outside the folders it mounted, such as software or files people saved
    there: `docker ps -as` shows its size, `docker diff <container>` lists
    what changed in it, and `docker cp <container>:<path> <folder>` copies
    out what someone still needs. Then remove the old container and image,
    and any copy of private keys left in data folders.

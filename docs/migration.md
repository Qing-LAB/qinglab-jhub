# Moving from an older hub

The old data is never changed. The new hub gets new, empty folders. The old
folders stay where they are, untouched, and the new hub shows them
read-only, so each person copies over what they still need. Nothing decides
automatically where old data belongs: the people who own it do, following
the user guide (step 10).

1. **Snapshot first.** Snapshot the datasets that hold the old homes and the
   old shared data (for example `sudo zfs snapshot pool/data@pre-qinglab-jhub`;
   if the old homes are datasets of their own, add `-r`: without it the
   snapshot leaves them out).
2. **Give the new hub its own folders.** Follow docs/setup.md from the
   top through section 4 (the settings, the host, the folders, the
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
   The read-only view of the old data (step 6, at `/mnt/old`) keeps these
   owners and modes, as in the old hub. Look at the mode's last two digits
   (a leading digit, as in 2775, changes nothing here): the last is for
   everyone, the one before it for the home's group. 0 or 2 keeps them out.
   5 or 7 lets them list and read the home. 1 or 3 still lets them open any
   file in it whose name they know, such as `.bashrc`; 4 or 6 lets them see
   the names. The group is another person if its number is that person's uid
   (each person's own group has their uid's number), and everyone if it is
   the shared group's. Inside, each file's own mode still applies. So a home
   is open to others if its last digit is neither 0 nor 2 (as in 755, 775 or
   711), or if its group digit is neither 0 nor 2 (as in 750, 770 or 710) and
   its group is another person's or the shared one. Leave such a home out of
   the view (step 6) and copy its files over for its owner yourself, or tell
   its owner what others can see in it.
4. **Register the login.** Ask the university to register the hub for login
   (docs/setup.md, section 5), with the same host name and port as the old
   hub, so users keep their bookmark.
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
         # empty, read-only folder:
         # - type: tmpfs
         #   target: /mnt/old/home/<that home>
         #   tmpfs:
         #     mode: 0555
   ```
   and add it to `COMPOSE_FILE` in `.env` (`...:compose.local.yaml`). The old
   owners and modes apply under `/mnt/old`: each person reads their own old
   home, and other files as their modes allow (step 3). Files in the old
   shared folder that only its old group could read stay closed to the new
   group; the administrator can copy those for the group (step 10).
7. **Check the settings.** Run `sudo scripts/preflight.sh` until the port is
   its only FAIL line: the old hub still uses the port.
8. **Switch over.** Stop the old container (`docker stop <old container>`;
   don't remove it yet). Its restart policy says when Docker starts it by
   itself. If that is `always`
   (`docker inspect -f '{{.HostConfig.RestartPolicy.Name}}' <old container>`),
   also run `docker update --restart unless-stopped <old container>`, or the
   next reboot starts it again. Snapshot the old datasets again (for
   example `sudo zfs snapshot pool/data@switch-over`, with `-r` if step 1
   needed it): the old data as the old hub left it, including what users
   saved since step 1. Then go live as docs/setup.md, section 7, ends: on
   the image the test passed, with the certificate hook run once.
9. **Check.** Each user logs in, gets a new home, and finds their old files
   under `/mnt/old/home/<login name>`. A name not in `users.txt` must be
   refused.
10. **Everyone copies what they need**, following docs/user-guide.md, "Files
    from the older hub": their own work, the group's, data for everyone to
    read, and what not to copy.

    Copies belong to the person who made them. For data too large to copy, the
    administrator can move it on the host, after a snapshot, once the new hub
    is settled and rollback is no longer needed. `mv` within one filesystem
    copies nothing and keeps the owner and modes; between two datasets
    (step 2) it copies, which takes the time and the space of a copy. A
    folder moved into the shared folder keeps its old group and modes. To let
    the group work in it, first agree with its owner (their private files in
    it become readable and writable by the group), take a snapshot, then run:
    ```bash
    sudo chgrp -R <JHUB_SHARED_GID> <folder>    # the number: the group exists only in the container
    sudo chmod -R g+rwX <folder>
    sudo find <folder> -type d -exec chmod g+s {} +
    ```
11. **Roll back if needed.** `docker compose down`, then start the old
    container again. The old folders were never changed, so it finds
    everything as it was. Files made in the new hub stay in the new folders.
12. **Finish.** When everyone has what they need, announce that `/mnt/old`
    goes away (recreating the container also stops running jobs), remove
    `compose.local.yaml` from `COMPOSE_FILE` and recreate the container
    (`docker compose up -d`). The old folders stay on disk, with their
    snapshots (steps 1 and 8), until the administrator removes them by
    hand; the project never deletes them. Before removing the old
    container, check what it holds itself, outside the folders it mounted,
    such as software or files people saved there: `docker ps -as` shows its
    size, `docker diff <container>` lists what changed in it, and
    `docker cp <container>:<path> <folder>` copies out what someone still
    needs. Then remove the old container and its image
    (`docker rm <old container>`, then `docker image rm <old image>`), and
    any copy of a certificate's private key left in the old data folders.

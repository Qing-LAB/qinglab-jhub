# Moving from an older, hand-built hub

The principle: data stays where it is, and only the container is replaced.
Nothing is copied.

1. **Snapshot first.** Take a snapshot of the datasets holding homes and
   shared data (for example `zfs snapshot pool/data@pre-qinglab-jhub`).
2. **Record who owns what.** For each home, note its folder name and owner
   uid (`ls -ln`). These become `users.txt`.
3. **Retire accounts you're not keeping.** Move their homes into an archive
   folder (a rename within one filesystem copies nothing). List them in
   `users.txt` as `retired`, so their uids stay reserved and they can't log
   in.
4. **Register the login.** Request the client registration (docs/setup.md,
   section 5) for the same host name and port as the old hub, so users keep
   their bookmark.
5. **Test in parallel.** Run a test instance with `examples/test.env.example`
   (throwaway folders, test login, 127.0.0.1 only) while the old hub keeps
   running.
6. **Prepare the real folders.** Add the marker files and `users.txt`
   (docs/setup.md, sections 2 and 3). Old content keeps its old group; open up
   existing folders only where agreed (docs/storage.md). Existing homes keep
   their contents as they are, so a home without a `shared` link needs one
   made by its owner (docs/user-guide.md). Run `scripts/preflight.sh` until it
   passes. The old hub is still using the port, which preflight reports.
7. **Switch over.** Stop the old container (don't remove it yet), then
   `docker compose up -d`.
8. **Check.** Each user logs in and sees their files with the right owner. A
   name not in `users.txt` must be refused.
9. **Roll back if needed.** `docker compose down`, then start the old
   container again. Data was never moved, so nothing needs restoring.
10. **Clean up later.** Once the new hub has run for a while, remove the old
    container and image, and any copy of private keys left in data folders.

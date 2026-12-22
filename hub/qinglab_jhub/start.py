"""The container's entry point: prepare the container, then run the command.

Why code: the accounts of a site can't be built into the image, so they are
made when the container starts, which is what Docker's ENTRYPOINT is for. It
is Python so that it reads users.txt through qinglab_jhub.accounts, like the
hub, instead of parsing it again in a shell script.

Docker runs it as root at every start (ENTRYPOINT), followed by the command
(CMD: JupyterHub). Before running the command it:

1. Refuses to start unless users.txt is valid and both marker files exist,
   so it never creates homes, or writes shared work, on the wrong disk when
   a host folder isn't mounted. It also refuses a uid that is the number of
   another group, retired accounts included: files owned by that uid would
   be open to that group.
2. Creates the shared group, and the accounts in users.txt (except retired
   ones) with their uids. useradd creates a home only for an account that has
   none: mode 750, from /etc/skel, which holds the link shared -> /mnt/shared.
   An existing home is never written to, and its owner and mode never change.
3. Sets the top of the shared folder, and nothing inside it: owner = the
   first admin in users.txt, group = the shared group, mode 3775 (setgid: new
   content joins the group; sticky: only an entry's creator or the owner can
   rename or delete it). /mnt/shared is a mount point, so it can't be a link.
"""

import grp
import os
import pwd
import subprocess
import sys

from . import HOME_MARKER, HOME_ROOT, SHARED_DIR, SHARED_MARKER, STATE_DIR, USERS_FILE, accounts
from .accounts import FIRST_UID


def fail(message):
    sys.exit(f"qinglab-jhub: {message}")


def say(message):
    print(f"qinglab-jhub: {message}", flush=True)


def setting(name):
    value = os.environ.get(name, "")
    if not value:
        fail(f"{name} is not set (compose.yaml sets it)")
    return value


def lookup(getter, key):
    try:
        return getter(key)
    except KeyError:
        return None


def run(*command):
    """Run a system tool; it prints its own error, then the start stops."""
    if subprocess.run(command).returncode != 0:
        fail(f"failed: {' '.join(command)}")


def check_mounts():
    for marker, folder in ((HOME_MARKER, "home"), (SHARED_MARKER, "shared")):
        if not os.path.exists(marker):
            fail(f"missing {marker}. The {folder} directory is not mounted or not set up (docs/storage.md). Refusing to start.")


def ensure_shared_group(name, gid):
    group = lookup(grp.getgrnam, name)
    if group is None:
        run("groupadd", "--gid", gid, name)
    elif str(group.gr_gid) != gid:
        fail(f"group {name} exists in the image with gid {group.gr_gid}, not JHUB_SHARED_GID={gid}. Choose another JHUB_SHARED_GROUP.")


def check_uid_not_a_group(account):
    """Each account's uid is also its own group's number, never another group's."""
    group = lookup(grp.getgrgid, account.uid)
    if group and group.gr_name != account.name:
        fail(f"uid {account.uid} of {account.name} is also the number of group '{group.gr_name}'. Give {account.name} another uid.")


def ensure_account(account, shared_group):
    """Create the account unless it exists, with a group of the same number."""
    existing = lookup(pwd.getpwnam, account.name)
    if existing:
        if existing.pw_uid < FIRST_UID:
            fail(f"{account.name} is the name of a system account in the image (uid {existing.pw_uid}); it can't be a login name here.")
        if existing.pw_uid != account.uid:
            fail(
                f"{account.name} has uid {existing.pw_uid} in this container, but {account.uid} in users.txt. "
                "Recreate the container: docker compose up -d --force-recreate"
            )
        return
    if lookup(grp.getgrgid, account.uid) is None:
        run("groupadd", "--gid", str(account.uid), account.name)

    home = f"{HOME_ROOT}/{account.name}"
    has_home = os.path.lexists(home)
    if has_home and os.lstat(home).st_uid != account.uid:
        say(f"WARNING: {home} is owned by uid {os.lstat(home).st_uid}, not {account.uid}. Left unchanged; fix it by hand if needed.")
    run(
        "useradd", "--uid", str(account.uid), "--gid", str(account.uid), "--groups", shared_group,
        "--home-dir", home, "--no-create-home" if has_home else "--create-home", "-K", "HOME_MODE=0750",
        "--shell", "/bin/bash", account.name,
    )
    if not has_home:
        say(f"created a new home {home}, with the link shared -> {SHARED_DIR}")


def main():
    if len(sys.argv) < 2:
        fail("no command to run (the image's CMD)")
    try:
        users = accounts.load(USERS_FILE)
    except OSError as error:
        fail(f"cannot read {USERS_FILE} ({error.strerror}). Is the site directory mounted? See docs/setup.md.")
    except accounts.AccountsError as error:
        fail(str(error))
    check_mounts()

    shared_group = setting("JHUB_SHARED_GROUP")
    ensure_shared_group(shared_group, setting("JHUB_SHARED_GID"))
    for account in users:
        check_uid_not_a_group(account)
    for account in users:
        if not account.retired:
            ensure_account(account, shared_group)

    owner = next(account for account in users if account.admin)
    os.chown(SHARED_DIR, owner.uid, grp.getgrnam(shared_group).gr_gid)
    os.chmod(SHARED_DIR, 0o3775)
    say(f"{SHARED_DIR}: owner {owner.name}, group {shared_group}, mode 3775")

    os.makedirs(STATE_DIR, exist_ok=True)
    os.chmod(STATE_DIR, 0o700)
    os.execvp(sys.argv[1], sys.argv[1:])

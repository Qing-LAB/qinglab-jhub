"""The container's entry point: prepare the container, then run the command.

Why code: the accounts of a site can't be built into the image, so they are
made when the container starts, which is what Docker's ENTRYPOINT is for. It
is Python so that it reads users.txt through qinglab_jhub.accounts, like the
hub, instead of parsing it again in a shell script. JupyterHub's own way to
make accounts (LocalAuthenticator.create_system_users) doesn't fit: it only
logs a failure and starts anyway, checks names but not uids, and makes an
account for every user in the hub's database, not only those in users.txt.

Docker runs it as root at every start (ENTRYPOINT), followed by the command
(CMD: JupyterHub). Before running the command it:

1. Refuses to start unless users.txt is valid and both marker files exist,
   so it never creates homes, or writes shared work, on the wrong disk when
   a host folder isn't mounted. It also refuses a uid that is the number of
   another group, retired accounts included (files owned by that uid would
   be open to that group), a login name that is a system account, a shared
   group name the image already has with another number or a number it
   already has under another name, and an existing home owned by another
   uid (checked for every account it creates, before any is created, so a
   corrected users.txt starts on the next restart). Each refusal says what
   is wrong, what to change, and the document section.
2. Creates the shared group, and the accounts in users.txt (except retired
   ones) with their uids. useradd creates a home only for an account that has
   none: mode 750 (the image's login.defs), from /etc/skel, which holds the
   link shared -> /mnt/shared. An existing home is never written to, and its
   owner and mode never change.
3. Sets the top of the shared folder, and nothing inside it: owner = the
   first admin in users.txt, group = the shared group, mode 3775 (setgid: new
   content joins the group; sticky: only an entry's creator or the owner can
   rename or delete it). /mnt/shared is a mount point, so it can't be a link.
4. Keeps the hub's state folder private (mode 700).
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
    for marker, folder, setting in (
        (HOME_MARKER, "home", "JHUB_HOME_DIR"),
        (SHARED_MARKER, "shared", "JHUB_SHARED_DIR"),
    ):
        if not os.path.exists(marker):
            fail(
                f"missing {marker}: the {folder} folder is not mounted, or not set up. Check {setting} in "
                "the env file and that the host folder is mounted, then create the marker once "
                "(docs/setup.md, section 2). Refusing to start."
            )


def ensure_shared_group(name, gid):
    group = lookup(grp.getgrnam, name)
    if group is None:
        taken = lookup(grp.getgrgid, int(gid)) if gid.isdigit() else None
        if taken is not None:
            fail(
                f"JHUB_SHARED_GID={gid} is the number of group '{taken.gr_name}', which the image already "
                "has. Set JHUB_SHARED_GID in the env file to a number the image doesn't use "
                "(docs/users.md, \"The file\")."
            )
        run("groupadd", "--gid", gid, name)
    elif str(group.gr_gid) != gid:
        fail(
            f"JHUB_SHARED_GROUP={name} is a group the image already has, with gid {group.gr_gid}, not "
            f"JHUB_SHARED_GID={gid}. Set JHUB_SHARED_GROUP in the env file to a new name "
            "(docs/users.md, \"The file\")."
        )


def check_uid_not_a_group(account, shared_group):
    """Each account's uid is also its own group's number, never another group's."""
    group = lookup(grp.getgrgid, account.uid)
    if group is None or group.gr_name == account.name:
        return
    problem = f"uid {account.uid} of {account.name} in users.txt is also the number of group '{group.gr_name}'"
    if group.gr_name == shared_group:
        fail(
            f"{problem}, the shared group (JHUB_SHARED_GID). If {account.uid} already owns "
            f"{account.name}'s files, set JHUB_SHARED_GID in the env file to an unused number (files "
            f"already in the shared folder keep the old one); otherwise give {account.name} an unused "
            f"uid (docs/users.md, \"The file\")."
        )
    fail(f"{problem}. Give {account.name} an unused uid in users.txt (docs/users.md, \"The file\").")


def check_home_owner(account):
    """An existing home belongs to the uid users.txt gives; the start never changes its owner."""
    home = f"{HOME_ROOT}/{account.name}"
    if os.path.lexists(home) and os.lstat(home).st_uid != account.uid:
        fail(
            f"{home} is owned by uid {os.lstat(home).st_uid}, not {account.uid} as {account.name}'s line in "
            "users.txt says. If the uid in users.txt is wrong, correct it (docs/users.md, \"The file\"). If "
            f"the home is a new, empty folder (such as a dataset made for {account.name}), give it to them on "
            f"the host, where it is {account.name} in the folder JHUB_HOME_DIR names in the env file: sudo "
            f"chown {account.uid}:{account.uid} and sudo chmod 750 on it (docs/storage.md, \"What the host "
            "must provide\", 4). Refusing to start."
        )


def ensure_account(account, shared_group):
    """Create the account unless it exists, with a group of the same number."""
    existing = lookup(pwd.getpwnam, account.name)
    if existing:
        if existing.pw_uid < FIRST_UID:
            fail(
                f"{account.name} in users.txt is the name of a system account in the image "
                f"(uid {existing.pw_uid}), so it can't be a login name here. Remove that line "
                "(docs/users.md, \"The file\")."
            )
        if existing.pw_uid != account.uid:
            fail(
                f"{account.name} has uid {existing.pw_uid} in this container, but {account.uid} in users.txt. "
                "Recreate the container, with the same env file (docs/users.md, \"Apply a change\")."
            )
        return
    if lookup(grp.getgrgid, account.uid) is None:
        run("groupadd", "--gid", str(account.uid), account.name)

    home = f"{HOME_ROOT}/{account.name}"
    has_home = os.path.lexists(home)
    run(
        "useradd", "--uid", str(account.uid), "--gid", str(account.uid), "--groups", shared_group,
        "--home-dir", home, "--no-create-home" if has_home else "--create-home",
        "--shell", "/bin/bash", account.name,
    )
    if not has_home:
        say(f"created a new home {home}, with the link shared -> {SHARED_DIR}")


def main():
    try:
        users = accounts.load(USERS_FILE)
    except OSError as error:
        fail(f"cannot read {USERS_FILE} ({error.strerror}). Is the site folder mounted, with users.txt in it? (docs/setup.md, section 3)")
    except accounts.AccountsError as error:
        fail(f"{error} (docs/users.md, \"The file\")")
    check_mounts()

    shared_group = os.environ["JHUB_SHARED_GROUP"]  # compose.yaml sets both
    ensure_shared_group(shared_group, os.environ["JHUB_SHARED_GID"])
    for account in users:
        check_uid_not_a_group(account, shared_group)
        if not account.retired:
            check_home_owner(account)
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

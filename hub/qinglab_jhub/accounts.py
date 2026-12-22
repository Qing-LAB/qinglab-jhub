"""users.txt: who may log in, their uid, who is admin, and who is retired.

One account per line, "name uid [admin|retired]"; "#" starts a comment.
- admin: a JupyterHub administrator.
- retired: a former user. They can't log in, and the container has no Linux
  account for them, but their uid stays reserved because it still owns their
  files.

Why code: JupyterHub takes who may log in and who is admin as settings, and
Linux needs each account's uid; neither reads a file like this. This module
is the only code that reads it, for both the hub's settings and the
accounts start.py creates, so they always agree. It validates the whole
file and changes nothing. It needs only the standard library, so it also
checks a file on the host, before the hub has started (docs/users.md):
    PYTHONPATH=hub python3 -B -m qinglab_jhub.accounts <users.txt>
"""

import grp
import pwd
import re
import sys
from dataclasses import dataclass

NAME = re.compile(r"[a-z_][a-z0-9_.-]{0,31}")
UID = re.compile(r"[0-9]+")
FIRST_UID = 1000
FLAGS = ("admin", "retired")


@dataclass(frozen=True)
class Account:
    name: str
    uid: int
    admin: bool = False
    retired: bool = False


class AccountsError(ValueError):
    """users.txt is invalid."""


def load(path):
    """Return the accounts in the file, in order. Raises AccountsError."""
    accounts = []
    with open(path) as f:
        for number, line in enumerate(f, 1):
            fields = line.split("#", 1)[0].split()
            if not fields:
                continue
            where = f"{path}, line {number}"
            if len(fields) not in (2, 3) or not UID.fullmatch(fields[1]):
                raise AccountsError(f"{where}: expected 'name uid [admin|retired]'")
            name, uid, flag = fields[0], int(fields[1]), "".join(fields[2:])
            if not NAME.fullmatch(name):
                raise AccountsError(f"{where}: invalid user name '{name}'")
            if uid < FIRST_UID:
                raise AccountsError(f"{where}: uid {uid} is below {FIRST_UID}")
            if flag and flag not in FLAGS:
                raise AccountsError(f"{where}: unknown '{flag}' (use admin or retired)")
            for other in accounts:
                if name == other.name or uid == other.uid:
                    raise AccountsError(f"{where}: '{name} {uid}' repeats the name or uid of '{other.name} {other.uid}'")
            accounts.append(Account(name, uid, admin=flag == "admin", retired=flag == "retired"))
    if not any(account.admin for account in accounts):
        raise AccountsError(f"{path}: no account is marked admin (add 'admin' after one uid)")
    return accounts


def main():
    """Check users.txt and list its accounts, with the next free uid."""
    if len(sys.argv) != 2:
        sys.exit("usage: PYTHONPATH=hub python3 -B -m qinglab_jhub.accounts <users.txt> (docs/users.md)")
    path = sys.argv[1]
    try:
        accounts = load(path)
    except (OSError, AccountsError) as error:
        sys.exit(f"{path}: {error}" if isinstance(error, OSError) else str(error))
    for account in accounts:
        print(f"{account.name:<16} {account.uid:<7} {'admin' if account.admin else 'retired' if account.retired else ''}")
    print(f"{path} is valid. The next free uid is {next_free_uid(accounts)}.")


def next_free_uid(accounts):
    """The next uid above those in the file that is no user or group where this runs either."""
    in_use = {a.uid for a in accounts} | {g.gr_gid for g in grp.getgrall()} | {u.pw_uid for u in pwd.getpwall()}
    uid = max(a.uid for a in accounts) + 1
    while uid in in_use:
        uid += 1
    return uid


if __name__ == "__main__":
    main()

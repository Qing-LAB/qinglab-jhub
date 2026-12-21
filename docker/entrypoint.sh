#!/bin/bash
# Creates the accounts listed in users.txt, sets the top of the shared folder,
# then starts JupyterHub.
#
# Safety rules:
# - It never writes into an existing home, and never changes its owner or
#   permissions. Only a home it creates gets the link shared -> /mnt/shared.
# - It refuses to start if the home or shared folder is not mounted (marker
#   file missing), so it never creates empty homes or writes shared work to
#   the wrong disk.
set -euo pipefail

SITE_DIR=/srv/jhub
USERS_FILE="$SITE_DIR/users.txt"
HOME_ROOT=/home
MARKER=.qinglab-jhub-home
SHARED_MARKER=/mnt/shared/.qinglab-jhub-shared
SHARED_GROUP="${JHUB_SHARED_GROUP:?set in compose.yaml}"
SHARED_GID="${JHUB_SHARED_GID:?set in compose.yaml}"
ADMIN=""

die() { echo "qinglab-jhub: $*" >&2; exit 1; }

[ -r "$USERS_FILE" ] || die "missing $USERS_FILE. Is the site directory mounted? See docs/setup.md."
[ -e "$HOME_ROOT/$MARKER" ] || die "missing $HOME_ROOT/$MARKER. The home directory is not mounted or not set up (docs/storage.md). Refusing to start."
[ -e "$SHARED_MARKER" ] || die "missing $SHARED_MARKER. The shared directory is not mounted or not set up (docs/storage.md). Refusing to start."

getent group "$SHARED_GROUP" >/dev/null || groupadd --gid "$SHARED_GID" "$SHARED_GROUP"

while read -r name uid _rest; do
    case "$name" in ''|\#*) continue ;; esac
    [[ "$name" =~ ^[a-z_][a-z0-9_.-]{0,31}$ ]] || die "invalid username '$name' in users.txt"
    if ! [[ "$uid" =~ ^[0-9]+$ ]] || [ "$uid" -lt 1000 ]; then
        die "invalid uid '$uid' for $name in users.txt (must be a number >= 1000)"
    fi

    holder=$(getent passwd "$uid" | cut -d: -f1 || true)
    if [ -n "$holder" ] && [ "$holder" != "$name" ]; then
        die "uid $uid for $name is already used by '$holder'"
    fi

    group_holder=$(getent group "$uid" | cut -d: -f1 || true)
    if [ -n "$group_holder" ] && [ "$group_holder" != "$name" ]; then
        die "uid $uid for $name is also the gid of group '$group_holder'; pick another uid"
    fi
    _rest="${_rest%%#*}"   # drop an inline comment, as jupyterhub_config.py does
    case " $_rest " in *" admin "*) [ -n "$ADMIN" ] || ADMIN="$name" ;; esac

    if ! getent passwd "$name" >/dev/null; then
        [ -n "$group_holder" ] || groupadd --gid "$uid" "$name"
        useradd --no-create-home --uid "$uid" --gid "$uid" --groups "$SHARED_GROUP" \
                --home-dir "$HOME_ROOT/$name" --shell /bin/bash "$name"
    fi

    home="$HOME_ROOT/$name"
    if [ ! -e "$home" ]; then
        install -d -m 750 -o "$uid" -g "$uid" "$home"
        ln -s /mnt/shared "$home/shared" && chown -h "$uid:$uid" "$home/shared"
        echo "qinglab-jhub: created a new home $home, with the link shared -> /mnt/shared"
    else
        owner=$(stat -c %u "$home")
        if [ "$owner" != "$uid" ]; then
            echo "qinglab-jhub: WARNING: $home is owned by uid $owner, not $uid. Left unchanged; fix it by hand if needed." >&2
        fi
    fi
done < "$USERS_FILE"

# The top of the shared folder, and nothing inside it: owner = the first admin
# in users.txt, group = the shared group, mode 3775 (setgid: new content joins
# the group; sticky: only an entry's creator or the admin can rename or delete
# it). /mnt/shared is a mount point, so it cannot be swapped for a symlink.
[ -n "$ADMIN" ] || die "users.txt marks no account as admin (add 'admin' after one uid)."
chown "$ADMIN:$SHARED_GROUP" /mnt/shared
chmod 3775 /mnt/shared
echo "qinglab-jhub: /mnt/shared: owner $ADMIN, group $SHARED_GROUP, mode 3775"

install -d -m 700 "$SITE_DIR/state"

exec "$HUB_VENV/bin/jupyterhub" -f /opt/jupyterhub/jupyterhub_config.py

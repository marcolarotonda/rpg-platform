#!/usr/bin/env bash
# Add a user to the docker group, so it can run docker without sudo (the deploy scripts
# need it). The docker group is root-equivalent: only for users that already have sudo.
# Safe to run again.
#
# Usage, on the server:  sudo ./setup-docker-group.sh [user]    default: admin
# From the PC:           ssh -i <pem> admin@<host> 'sudo bash -s' < infra/setup-docker-group.sh   (from prod/)
# The new group applies to new sessions: log out and back in (ssh) afterwards.
set -euo pipefail

TARGET="${1:-admin}"

[ "$(id -u)" -eq 0 ] || { echo "run as root: sudo $0 [user]"; exit 1; }
id "$TARGET" >/dev/null 2>&1 || { echo "user $TARGET not found"; exit 1; }
getent group docker >/dev/null || { echo "group docker not found: is Docker installed?"; exit 1; }

if id -nG "$TARGET" | tr ' ' '\n' | grep -qx docker; then
    echo "==> $TARGET is already in the docker group"
else
    echo "==> add $TARGET to the docker group"
    usermod -aG docker "$TARGET"
fi

# check with the new group without waiting for a new login
if su - "$TARGET" -c 'sg docker -c "docker info --format {{.ServerVersion}}"' >/dev/null 2>&1; then
    echo "    ok: $TARGET can use docker (in new ssh sessions)"
else
    echo "    WARNING: docker still not usable by $TARGET, check the daemon: systemctl status docker"
    exit 1
fi
echo "Log out and back in (ssh) to use docker without sudo."

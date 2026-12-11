#!/usr/bin/env bash
# Create and enable a swap file, kept across reboots, with a low swappiness.
# Same setup as the old server: 1 GB /swapfile, vm.swappiness=10 (swap used only when
# RAM is nearly full). Safe to run again: steps already done are skipped.
#
# Usage, on the server:  sudo ./setup-swap.sh [size]     size for fallocate, default 1G
# From the PC:           ssh -i <pem> admin@<host> 'sudo bash -s' < infra/setup-swap.sh   (from prod/)
set -euo pipefail

SIZE="${1:-1G}"
SWAPFILE=/swapfile
SWAPPINESS=10
SYSCTL_FILE=/etc/sysctl.d/99-swappiness.conf

[ "$(id -u)" -eq 0 ] || { echo "run as root: sudo $0 [size]"; exit 1; }

if swapon --show=NAME --noheadings | grep -qx "$SWAPFILE"; then
    echo "==> $SWAPFILE already active, left as is"
elif [ -e "$SWAPFILE" ]; then
    echo "==> $SWAPFILE exists but is not active: enabling it"
    chmod 600 "$SWAPFILE"
    swapon "$SWAPFILE"
else
    if [ -n "$(swapon --show=NAME --noheadings)" ]; then
        echo "other swap already active:"
        swapon --show
        echo "not creating $SWAPFILE (remove the other swap first if you want this one)"
        exit 1
    fi
    echo "==> create $SWAPFILE ($SIZE)"
    # fallocate is instant; some filesystems don't support it for swap, dd always works
    if ! fallocate -l "$SIZE" "$SWAPFILE" 2>/dev/null; then
        rm -f "$SWAPFILE"
        dd if=/dev/zero of="$SWAPFILE" bs=1M count="$(numfmt --from=iec "$SIZE" | awk '{print int($1/1048576)}')" status=progress
    fi
    chmod 600 "$SWAPFILE"
    mkswap "$SWAPFILE" >/dev/null
    swapon "$SWAPFILE"
fi

if grep -qE "^\s*$SWAPFILE\s" /etc/fstab; then
    echo "==> /etc/fstab already has $SWAPFILE"
else
    echo "==> add $SWAPFILE to /etc/fstab (enabled at boot)"
    cp /etc/fstab /etc/fstab.bak-swap
    echo "$SWAPFILE none swap sw 0 0" >>/etc/fstab
fi

echo "==> vm.swappiness=$SWAPPINESS ($SYSCTL_FILE)"
echo "vm.swappiness=$SWAPPINESS" >"$SYSCTL_FILE"
sysctl -q -p "$SYSCTL_FILE"

echo
swapon --show
free -m | grep -i swap
echo "swappiness: $(cat /proc/sys/vm/swappiness)"

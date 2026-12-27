#!/bin/bash
set -e

# Build an ext4 image of the SynLink Debian rootfs (for p6, "rootfs").
# 4 GiB filesystem, grown to fill the 12 GiB p6 on first boot
# (x-systemd.growfs in fstab).
#
# Prerequisites: Debian rootfs at $BASEDIR/synlink-rootfs
#                (debootstrap + scripts/build/rootfs-setup.sh)
#
# Usage: sudo scripts/build/rootfs-image.sh [output.img]

REPODIR="$(cd "$(dirname "$0")/../.." && pwd)"
BASEDIR="$(dirname "$REPODIR")"
ROOTFS="${ROOTFS:-$BASEDIR/synlink-rootfs}"
ROOTFS_IMG="${1:-$BASEDIR/synlink-image/synlink-rootfs.img}"
ROOTFS_IMG_MB=4096

[ "$(id -u)" = 0 ] || { echo "ERROR: run as root (sudo)"; exit 1; }
if [ ! -d "$ROOTFS/etc" ]; then
    echo "ERROR: Rootfs not found at $ROOTFS"
    echo "Run scripts/build/rootfs-setup.sh first."
    exit 1
fi
if mountpoint -q "$ROOTFS/dev" || mountpoint -q "$ROOTFS/proc"; then
    echo "ERROR: $ROOTFS still has bind mounts"; exit 1
fi

echo "=== Building SynLink AraOS rootfs image (${ROOTFS_IMG_MB} MB) ==="
mkdir -p "$(dirname "$ROOTFS_IMG")"
rm -f "$ROOTFS_IMG"
dd if=/dev/zero of="$ROOTFS_IMG" bs=1M count=0 seek=$ROOTFS_IMG_MB 2>/dev/null
mkfs.ext4 -L rootfs -q "$ROOTFS_IMG"

MNT="$(mktemp -d /tmp/synlink-rootfs-mount.XXXXXX)"
# || true: with set -e a failing umount here would become the exit status.
trap 'umount "$MNT" 2>/dev/null || true; rmdir "$MNT" 2>/dev/null || true' EXIT
mount -o loop "$ROOTFS_IMG" "$MNT"
echo "Copying rootfs contents..."
cp -a "$ROOTFS"/. "$MNT"/
df -h "$MNT"
umount "$MNT"
# e2fsck: 0 = clean, 1 = errors corrected; 4 and up = errors left or a
# failure, so the image isn't usable.
rc=0; e2fsck -fy "$ROOTFS_IMG" >/dev/null || rc=$?
if [ "$rc" -ge 4 ]; then
    echo "ERROR: e2fsck exit $rc on $ROOTFS_IMG: filesystem errors left uncorrected" >&2
    exit 1
fi
sha256sum "$ROOTFS_IMG" | tee "$ROOTFS_IMG.sha256"
echo "Image ready: $ROOTFS_IMG"

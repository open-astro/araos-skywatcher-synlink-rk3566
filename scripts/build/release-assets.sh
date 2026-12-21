#!/bin/bash
set -euo pipefail

# Package the built images as release assets, the names scripts/install
# downloads (lib/release.sh):
#   openastro-synlink-boot.img.xz   + .sha256
#   openastro-synlink-rootfs.img.xz + .sha256
#
# Usage: scripts/build/release-assets.sh OUTDIR [boot.img] [rootfs.img]
#        (defaults: ../synlink-image/synlink-boot-6.18.43.img and
#         ../synlink-image/synlink-rootfs.img)

REPODIR="$(cd "$(dirname "$0")/../.." && pwd)"
BASEDIR="$(dirname "$REPODIR")"
OUT="${1:?usage: $0 OUTDIR [boot.img] [rootfs.img]}"
BOOT="${2:-$BASEDIR/synlink-image/synlink-boot-6.18.43.img}"
ROOTFS="${3:-$BASEDIR/synlink-image/synlink-rootfs.img}"

[ "$(head -c 8 "$BOOT")" = "ANDROID!" ] || { echo "ERROR: $BOOT is not an Android boot image" >&2; exit 1; }
[ "$(/usr/sbin/blkid -o value -s LABEL "$ROOTFS")" = rootfs ] \
    || { echo "ERROR: $ROOTFS is not an AraOS rootfs (ext4 labelled 'rootfs')" >&2; exit 1; }

mkdir -p "$OUT"
pack() {   # pack SRC NAME
    echo "Compressing $1 -> $OUT/$2.xz"
    xz -T0 -6 -c "$1" > "$OUT/$2.xz.part"
    mv "$OUT/$2.xz.part" "$OUT/$2.xz"
    (cd "$OUT" && sha256sum "$2.xz" > "$2.xz.sha256")
    # The image inside must be byte-identical to the source (each read once).
    local src
    src="$(sha256sum < "$1" | cut -d' ' -f1)"
    [ "$(xz -dc "$OUT/$2.xz" | sha256sum | cut -d' ' -f1)" = "$src" ] \
        || { echo "ERROR: $2.xz does not unpack to $1" >&2; exit 1; }
    echo "  $(cat "$OUT/$2.xz.sha256")"
    echo "  image inside: $src"
}
pack "$BOOT" openastro-synlink-boot.img
pack "$ROOTFS" openastro-synlink-rootfs.img
ls -l "$OUT"

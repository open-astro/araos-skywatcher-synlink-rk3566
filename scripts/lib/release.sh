#!/bin/bash
# Sky-Watcher SynLink - find, download and unpack the AraOS release images.
# Sourced by scripts/install, after lib/synlink.sh (step/ok/info/warn/die).
#
# A release carries two images, one per partition AraOS replaces:
#   openastro-synlink-boot.img.xz     kernel boot image for p3
#   openastro-synlink-rootfs.img.xz   Debian rootfs for p6
# each with a .sha256 of the .xz file. Names carry no version: the tag does.
#
# Which release:
#   --release TAG (or OPENASTRO_RELEASE=TAG)  that release
#   otherwise                                 the newest one, pre-releases
#                                             included (GitHub's releases/latest
#                                             skips pre-releases)
# Offline, the newest release already downloaded is used.

RELEASE_REPO="${SYNLINK_RELEASE_REPO:-open-astro/araos-skywatcher-synlink-rk3566}"
# Test hook: where the assets are served from, instead of GitHub.
RELEASE_DOWNLOAD="${SYNLINK_RELEASE_DOWNLOAD:-https://github.com/$RELEASE_REPO/releases/download}"
RELEASE_ASSETS="openastro-synlink-boot.img openastro-synlink-rootfs.img"

# v + digit, then letters, digits, dots and hyphens (also a cache dir name).
valid_tag() {
    case "$1" in
        v[0-9]*) case "$1" in *[!v0-9A-Za-z.-]*) return 1 ;; *) return 0 ;; esac ;;
        *) return 1 ;;
    esac
}

# Prints the newest release's tag, drafts excluded, pre-releases included.
newest_release_tag() {
    curl -fsSL --connect-timeout 5 --max-time 20 \
        -H "Accept: application/vnd.github+json" \
        "https://api.github.com/repos/$RELEASE_REPO/releases?per_page=20" 2>/dev/null \
    | python3 -I -c '
import json, sys
for r in json.load(sys.stdin):
    if not r.get("draft"):
        print(r["tag_name"]); break
' 2>/dev/null
}

# resolve_release TAG IMAGES_DIR -> sets RELEASE_TAG
resolve_release() {
    local want="$1" images_dir="$2" tag="" cached
    if [ -n "$want" ]; then
        valid_tag "$want" || die "'$want' is not a release tag (like v2026.12.21)"
        RELEASE_TAG="$want"
        return 0
    fi
    tag="$(newest_release_tag || true)"
    if valid_tag "$tag"; then
        RELEASE_TAG="$tag"
        return 0
    fi
    # Offline: the newest release already unpacked here.
    cached="$(ls -1d "$images_dir"/v*/.complete 2>/dev/null | sed 's#/\.complete$##' | sort -V | tail -n 1)"
    if [ -n "$cached" ] && valid_tag "$(basename "$cached")"; then
        RELEASE_TAG="$(basename "$cached")"
        warn "could not reach GitHub; using the release already downloaded: $RELEASE_TAG"
        return 0
    fi
    die "could not find the AraOS release on GitHub (no network, or GitHub's limit of 60 lookups an hour?).
    Check the connection, or pass --release TAG, or --boot and --rootfs."
}

# fetch_release IMAGES_DIR -> sets BOOT_IMG and ROOTFS_IMG to the unpacked
# images of RELEASE_TAG, in IMAGES_DIR/<tag>/. Each .xz is checked against
# its .sha256 before it is unpacked; .complete marks a finished, checked set,
# so a later run reuses it without the network.
fetch_release() {
    local dir="$1/$RELEASE_TAG" name url
    BOOT_IMG="$dir/openastro-synlink-boot.img"
    ROOTFS_IMG="$dir/openastro-synlink-rootfs.img"
    if [ -f "$dir/.complete" ] && [ -f "$BOOT_IMG" ] && [ -f "$ROOTFS_IMG" ]; then
        ok "release $RELEASE_TAG (downloaded before: $dir)"
        return 0
    fi
    command -v xz >/dev/null || die "xz is missing: install xz-utils and re-run."
    mkdir -p "$dir"
    rm -f "$dir/.complete"
    info "downloading release $RELEASE_TAG from github.com/$RELEASE_REPO"
    for name in $RELEASE_ASSETS; do
        url="$RELEASE_DOWNLOAD/$RELEASE_TAG/$name.xz"
        curl -fsSL --retry 3 --connect-timeout 10 -o "$dir/$name.xz.sha256" "$url.sha256" \
            || die "could not download $url.sha256"
        curl -fL --retry 3 --connect-timeout 10 --progress-bar -o "$dir/$name.xz.part" "$url" \
            || die "could not download $url"
        [ "$(sha256sum < "$dir/$name.xz.part" | cut -d' ' -f1)" = "$(cut -d' ' -f1 "$dir/$name.xz.sha256")" ] \
            || { rm -f "$dir/$name.xz.part"; die "$name.xz does not match its sha256 (bad download?); run again."; }
        mv "$dir/$name.xz.part" "$dir/$name.xz"
        ok "$name.xz downloaded, sha256 matches"
        # conv=sparse keeps the rootfs's empty space as holes: ~1 GB on disk
        # instead of 4 GB.
        progress cat --label "Unpacking" "$dir/$name.xz" | xz -dc | dd of="$dir/$name.part" bs=1M iflag=fullblock conv=sparse status=none \
            || { rm -f "$dir/$name.part"; die "could not unpack $name.xz"; }
        mv "$dir/$name.part" "$dir/$name"
        rm -f "$dir/$name.xz"
    done
    touch "$dir/.complete"
    give_back "$1"
    ok "release $RELEASE_TAG unpacked in $dir"
}

#!/bin/bash
# Shared helpers for scripts/backup, scripts/install and scripts/restore-stock.
#
# Every one of them reaches the eMMC the same way, the only way that sees
# all of it (see tools/ums-bootmode/README.md):
#
#   maskrom (pads)  ->  rk-flashtool db <UMS boot-mode loader>
#                   ->  stock U-Boot runs "ums mmc 0"
#                   ->  the whole eMMC is a USB disk here (2207:0010)
#
# The disk is only ever used after it passes check_layout: right USB device,
# GPT names and the exact stock start/size of every system partition.
#
# Source after setting REPODIR. Needs root.

# shellcheck disable=SC2034  # constants used by the scripts that source this
RKFLASHTOOL_REPO="${RKFLASHTOOL_REPO:-https://github.com/open-astro/araos-zwo-asiair-plus-rk3568.git}"
SPL_LOADER_NAME="rk356x_spl_loader_v1.23.114.bin"
UMS_LOADER_SHA256="5ca5b797ea034c6bad600591c711bd79de0247825f2fd55f93b96851c0dcb29a"
TIMEOUT="${TIMEOUT:-600}"

# Stock SynLink GPT (512-byte sectors), identical on every unit. AraOS writes
# only p3 (boot) and p6 (rootfs). A backup covers the whole eMMC, or with
# --system-only LBA 0 up to SYNLINK.
#            name      start     size
SYNLINK_PARTS="uboot     16384     8192
misc      24576     8192
boot      32768     131072
recovery  163840    131072
backup    294912    65536
rootfs    360448    25165824
oem       25526272  262144"
P3_START=32768;     P3_SIZE=131072
P6_START=360448;    P6_SIZE=25165824
SYSTEM_SECTORS=25788416          # LBA 0 .. end of oem = start of SYNLINK

# ------------------------------------------------------------- output -----

BOLD=$'\e[1m'; RED=$'\e[31m'; GRN=$'\e[32m'; YLW=$'\e[33m'; RST=$'\e[0m'
[ -t 1 ] || { BOLD=""; RED=""; GRN=""; YLW=""; RST=""; }
step() { echo; echo "${BOLD}==> $*${RST}"; }
info() { echo "    $*"; }
ok()   { echo "    ${GRN}OK${RST} $*"; }
warn() { echo "    ${YLW}!!${RST} $*"; }
die()  { echo; echo "${RED}ERROR:${RST} $*" >&2; exit 1; }

need_root() {
    [ "$(id -u)" -eq 0 ] || { echo "ERROR: run as root:  sudo $0 $*" >&2; exit 1; }
}

# Hand files back to the user who ran sudo, so they aren't stuck root-owned.
give_back() {
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
        chown -R "$SUDO_USER": "$@" 2>/dev/null || true
    fi
}

gb() { awk -v s="$1" 'BEGIN{printf "%.1f GB", s * 512 / 1e9}'; }   # gb <sectors>

# The last thing a script prints: unmistakably finished.
finished() {
    echo
    echo "${GRN}${BOLD}============================================================${RST}"
    echo "${GRN}${BOLD}  FINISHED: $*${RST}"
    echo "${GRN}${BOLD}============================================================${RST}"
    echo
}

# Copy or hash with a percentage and the time left; see lib/progress.py.
progress() { python3 -I "$REPODIR/scripts/lib/progress.py" "$@"; }

ask_yes() {   # ask_yes "question" -> 0 on y/Y (default no); ASSUME_YES=1 skips
    [ "${ASSUME_YES:-0}" = 1 ] && return 0
    local a; read -rp "    $1 [y/N] " a
    case "$a" in [yY]*) return 0 ;; *) return 1 ;; esac
}

# ------------------------------------------------------- dependencies -----

check_deps() {
    local need=()
    command -v git        >/dev/null || need+=(git)
    command -v python3    >/dev/null || need+=(python3)
    command -v make       >/dev/null || need+=(build-essential)
    command -v g++        >/dev/null || need+=(build-essential)
    command -v autoreconf >/dev/null || need+=(autoconf automake)
    command -v pkg-config >/dev/null || need+=(pkg-config)
    pkg-config --exists libusb-1.0 2>/dev/null || need+=(libusb-1.0-0-dev)
    command -v lsblk      >/dev/null || need+=(util-linux)
    command -v lsusb      >/dev/null || need+=(usbutils)
    command -v curl       >/dev/null || need+=(curl)
    command -v xz         >/dev/null || need+=(xz-utils)
    if [ ${#need[@]} -gt 0 ]; then
        mapfile -t need < <(printf '%s\n' "${need[@]}" | sort -u)
        command -v apt-get >/dev/null \
            || die "missing: ${need[*]} - install them and re-run."
        info "installing: ${need[*]} (can take a few minutes)..."
        DEBIAN_FRONTEND=noninteractive apt-get update -qq
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${need[@]}" >/dev/null
    fi
    ok "the tools this script needs are installed"
}

# -------------------------------------------------------- rk-flashtool -----

# Sets TOOL (rk-flashtool binary) and SPL_LOADER (Rockchip's stock loader).
find_flashtool() {
    local d tooldir=""
    for d in "${RKFLASHTOOL_DIR:-}" \
             "$(dirname "$REPODIR")/araos-zwo-asiair-plus-rk3568" \
             "$(dirname "$REPODIR")/rk-flashtool" \
             "$REPODIR/.tools/rk-flashtool"; do
        [ -n "$d" ] && [ -f "$d/autogen.sh" ] && { tooldir="$d"; break; }
    done
    if [ -z "$tooldir" ]; then
        tooldir="$REPODIR/.tools/rk-flashtool"
        info "rk-flashtool not found - cloning $RKFLASHTOOL_REPO"
        mkdir -p "$REPODIR/.tools"
        git clone --depth 1 -q "$RKFLASHTOOL_REPO" "$tooldir" \
            || die "could not clone $RKFLASHTOOL_REPO (no network?)"
        give_back "$REPODIR/.tools"
    fi
    TOOL="$tooldir/rk-flashtool"
    if [ ! -f "$TOOL" ] || [ ! -x "$TOOL" ]; then
        info "building rk-flashtool (about a minute)..."
        ( cd "$tooldir" && ./autogen.sh >/dev/null 2>&1 && ./configure >/dev/null \
            && make -j"$(nproc)" >/dev/null ) || die "rk-flashtool build failed in $tooldir"
        give_back "$tooldir"
    fi
    [ -f "$TOOL" ] && [ -x "$TOOL" ] || die "no rk-flashtool binary at $TOOL"
    SPL_LOADER="$tooldir/blobs/$SPL_LOADER_NAME"
    [ -f "$SPL_LOADER" ] || die "Rockchip SPL loader not found: $SPL_LOADER"
    local rule=/etc/udev/rules.d/99-rk-rockusb.rules
    if [ ! -f "$rule" ] && [ -f "$tooldir/99-rk-rockusb.rules" ]; then
        cp "$tooldir/99-rk-rockusb.rules" "$rule"
        udevadm control --reload-rules 2>/dev/null || true
    fi
    ok "rk-flashtool: $TOOL"
}

# Sets UMS_LOADER: Rockchip's SPL loader with tools/ums-bootmode/ums.bin as
# its first stage, checked against the hash proven on hardware.
build_ums_loader() {
    WORK="${WORK:-$(mktemp -d)}"
    UMS_LOADER="$WORK/synlink-ums-bootmode-loader.bin"
    python3 -I "$REPODIR/tools/ums-bootmode/mkloader471.py" "$SPL_LOADER" \
        "$REPODIR/tools/ums-bootmode/ums.bin" "$UMS_LOADER" >/dev/null \
        || die "could not build the UMS boot-mode loader"
    [ "$(sha256sum < "$UMS_LOADER" | cut -c1-64)" = "$UMS_LOADER_SHA256" ] \
        || die "the UMS boot-mode loader does not match the tested one
    (is $SPL_LOADER a different version?)"
    ok "UMS boot-mode loader built and verified"
}

# ------------------------------------------------------- device states -----

VM_HINT="If this is a VM, the SynLink may have connected to the HOST instead:
    VMware: connect the device to this VM (Fusion: Virtual Machine > USB & Bluetooth;
            Workstation: VM > Removable Devices). VirtualBox: Devices > USB.
    Check with: lsusb | grep 2207"

maskrom_present() { "$TOOL" ld 2>/dev/null | grep -q Maskrom; }

# Prints the /dev node of every USB disk with Rockchip's UMS ID (2207:0010),
# one per line. That ID is Rockchip's generic one, not the SynLink's own, so
# enter_ums refuses to pick when there is more than one.
ums_disks() {
    local b p
    for b in /sys/block/sd*; do
        [ -e "$b/device" ] || continue
        p="$(readlink -f "$b/device")"
        while [ "$p" != / ] && [ ! -f "$p/idVendor" ]; do p="$(dirname "$p")"; done
        [ -f "$p/idVendor" ] || continue
        if [ "$(cat "$p/idVendor")" = 2207 ] && [ "$(cat "$p/idProduct")" = 0010 ] \
            && [ "$(cat "$b/size")" -gt 0 ]; then
            echo "/dev/$(basename "$b")"
        fi
    done
}
ums_disk() { local d; d="$(ums_disks | head -n 1)"; [ -n "$d" ] && echo "$d"; }

# Dies unless exactly one Rockchip UMS disk is attached.
only_one_ums_disk() {
    local all n
    all="$(ums_disks)"; n="$(printf '%s\n' "$all" | grep -c .)"
    [ "$n" -le 1 ] || die "$n Rockchip USB disks are attached ($(echo $all)).
    Connect only the SynLink and run this again; nothing was written."
}

ums_disk_present() { ums_disk >/dev/null; }

# wait_until <what> <test...>: poll until the test passes or TIMEOUT runs out.
wait_until() {
    local what="$1"; shift
    local start=$SECONDS hinted=0
    until "$@"; do
        [ $((SECONDS - start)) -ge "$TIMEOUT" ] && die "gave up waiting for $what after ${TIMEOUT}s.
    $VM_HINT"
        if [ $hinted -eq 0 ] && [ $((SECONDS - start)) -ge 30 ]; then
            warn "still waiting for $what..."
            echo "    $VM_HINT"
            hinted=1
        fi
        sleep 1
    done
}

maskrom_instructions() {
    cat <<'EOF'
    Your turn: start the SynLink in Maskrom, its USB recovery mode.
    (Photo of the pads: README.md, "Step 2".)

      1. Unplug the 12 V power AND the USB-C cable. Wait 10 seconds.
      2. Connect the SynLink's USB-C port to this computer.
      3. Find the row of 4 small pads marked "MASKROOM ... RECOVERY".
         Join the two LEFT pads with tweezers or a wire, and keep holding.
      4. Still holding, plug in the 12 V power.
      5. Keep holding until this script says "SynLink found", then let go.

    On a VM: when "Fuzhou Rockchip" appears, connect it to the VM.
    If "SYNLINK Storage" appears instead, the SynLink started normally:
    go back to 1 and try again.

    Waiting for the SynLink. There is nothing to press here: the script
    carries on by itself.
EOF
}

# Brings the SynLink to UMS and sets UMS_DEV. Already in UMS: uses it.
# SYNLINK_UMS_DEV=<block device> skips the USB part (testing against a disk
# image on a loop device); check_layout still has to pass.
enter_ums() {
    if [ -n "${SYNLINK_UMS_DEV:-}" ]; then
        UMS_DEV="$SYNLINK_UMS_DEV"
        warn "SYNLINK_UMS_DEV set: using $UMS_DEV instead of a USB device"
        return 0
    fi
    if UMS_DEV="$(ums_disk)"; then
        only_one_ums_disk
        ok "SynLink already connected as a USB disk: $UMS_DEV"
        return 0
    fi
    step "Connect the SynLink in Maskrom mode"
    if ! maskrom_present; then
        maskrom_instructions
        wait_until "the SynLink in Maskrom (USB 2207:350a)" maskrom_present
    fi
    ok "SynLink found. You can let go of the pads now."
    step "Opening the SynLink's storage as a USB disk"
    sleep 1
    # db reports failure here by design: the loader resets the chip
    # mid-transfer, then the stock U-Boot starts the USB disk.
    "$TOOL" db "$UMS_LOADER" >/dev/null 2>&1 || true
    info "waiting for the USB disk to appear (about 10 seconds)..."
    info "On a VM: connect \"Fuzhou Rockchip\" to the VM again if asked."
    wait_until "the SynLink USB disk (2207:0010)" ums_disk_present
    udevadm settle 2>/dev/null || true
    only_one_ums_disk
    UMS_DEV="$(ums_disk)"
    sleep 2
    ok "storage connected: $UMS_DEV ($(gb "$(blockdev --getsz "$UMS_DEV")"))"
}

# part <disk> <n>: partition device node (sdb -> sdb6, loop0/mmcblk0 -> ...p6)
part() { case "$1" in *[0-9]) echo "${1}p$2" ;; *) echo "$1$2" ;; esac; }

# Refuses anything that isn't the stock SynLink partition layout.
check_layout() {
    local dev="$1" n=0 name start size real_name real_start real_size p
    [ -b "$dev" ] || die "$dev is not a block device"
    udevadm settle 2>/dev/null || true
    # A desktop may auto-mount the SynLink's partitions the moment the disk
    # appears. Nothing may be mounted while we read or write the raw disk,
    # and the kernel can only re-read the partition table when none is.
    local m
    while read -r p m; do
        [ -n "$m" ] || continue
        info "unmounting $p ($m)"
        umount "$p" || die "could not unmount $p ($m). Unmount it and run this again; nothing was written."
    done < <(lsblk -nrpo NAME,MOUNTPOINT "$dev" | tail -n +2)
    blockdev --rereadpt "$dev" \
        || die "could not re-read the partition table of $dev (is something still using it?); nothing was written."
    udevadm settle 2>/dev/null || true
    while read -r name start size; do
        n=$((n + 1)); p="$(part "$dev" "$n")"
        [ -b "$p" ] || die "$p missing: not the SynLink partition layout"
        real_name="$(lsblk -dno PARTLABEL "$p")"
        real_start="$(cat "/sys/class/block/$(basename "$p")/start")"
        real_size="$(cat "/sys/class/block/$(basename "$p")/size")"
        [ "$real_name" = "$name" ] && [ "$real_start" = "$start" ] && [ "$real_size" = "$size" ] \
            || die "partition $n is '$real_name' at $real_start (+$real_size), expected '$name' at $start (+$size).
    This is not a stock-layout SynLink eMMC; nothing was written."
    done <<< "$SYNLINK_PARTS"
    [ "$(lsblk -dno PARTLABEL "$(part "$dev" 8)")" = SYNLINK ] \
        || die "partition 8 is not SYNLINK; nothing was written."
    ok "it is a SynLink, with the expected partitions"
}

# What is on p6 now: stock (ext4 'linuxroot'), araos (ext4 'rootfs'), or ?
rootfs_kind() {
    case "$(blkid -o value -s LABEL "$(part "$1" 6)" 2>/dev/null)" in
        linuxroot) echo stock ;;
        rootfs)    echo araos ;;
        *)         echo unknown ;;
    esac
}

# write_verified <src> <dev> <seek-sectors> [<skip-sectors> <count-sectors>]
# Copies src (or a sector range of it) to dev at seek, then reads it back
# and compares sha256. Dies on any mismatch. Both passes show a percentage.
write_verified() {
    local src="$1" dev="$2" seek="$3" skip="${4:-0}" count="${5:-}"
    local bytes
    if [ -n "$count" ]; then bytes=$((count * 512)); else bytes="$(stat -L -c %s "$src")"; fi
    [ $((bytes % 512)) -eq 0 ] || die "$src is not a whole number of sectors"
    local want got
    want="$(progress copy --label "Writing " --skip $((skip * 512)) --seek $((seek * 512)) \
        --count "$bytes" "$src" "$dev")" || die "write to $dev failed"
    # --direct: the read-back comes from the SynLink, not this computer's cache.
    got="$(progress hash --label "Checking" --direct --skip $((seek * 512)) \
        --count "$bytes" "$dev")" || die "could not read back what was written to $dev"
    [ -n "$want" ] && [ "$want" = "$got" ] || die "verify FAILED at sector $seek of $dev: wrote $want, read back $got"
    ok "written, and the SynLink's copy matches"
}

# Ends the UMS session. Only this disk is flushed: a plain "sync" would also
# wait for everything else this computer is writing.
leave_ums() {
    blockdev --flushbufs "$1" 2>/dev/null || true
    [ -n "${SYNLINK_UMS_DEV:-}" ] || timeout 30 eject "$1" 2>/dev/null || true
}

# ------------------------------------------------------------- backup -----

# Newest backup in a directory that has its .sha256 (no content checks).
latest_backup() {
    local f
    while IFS= read -r f; do
        [ -f "$f.sha256" ] && { echo "$f"; return 0; }
    done < <(ls -1t -- "$1"/*-synlink-*.img 2>/dev/null)
    return 1
}

# The rootfs (p6) label inside a backup image: linuxroot = stock.
image_rootfs_label() {
    dd if="$1" bs=512 skip=$((P6_START + 2)) count=1 status=none | od -An -c -j120 -N16 \
        | tr -d ' ' | sed 's/\\0.*//'
}

# Newest backup in a directory that can really bring the stock firmware
# back: covers the system region, holds the stock rootfs, and matches its
# .sha256 (read in full). Prints it, or nothing.
find_stock_backup() {
    local f
    while IFS= read -r f; do
        [ -f "$f.sha256" ] || { warn "$(basename "$f"): no .sha256, skipped" >&2; continue; }
        [ "$(stat -L -c %s "$f")" -ge $((SYSTEM_SECTORS * 512)) ] \
            || { warn "$(basename "$f"): too small for the system region, skipped" >&2; continue; }
        [ "$(image_rootfs_label "$f")" = linuxroot ] \
            || { warn "$(basename "$f"): not the stock rootfs, skipped" >&2; continue; }
        info "checking that your backup $(basename "$f") is undamaged" >&2
        [ "$(progress hash --label "Checking" "$f")" = "$(cut -c1-64 "$f.sha256")" ] \
            || { warn "$(basename "$f"): does not match its .sha256 (damaged), skipped" >&2; continue; }
        echo "$f"; return 0
    done < <(ls -1t -- "$1"/*-synlink-*.img 2>/dev/null)
    return 1
}

# True if a backup image covers all of <dev>, the SYNLINK partition (photos and
# videos) included.
backup_is_full() {   # <image> <dev>
    [ "$(stat -L -c %s "$1")" -ge $(( $(blockdev --getsz "$2") * 512 )) ]
}

# Free space a backup needs, in KB: the image plus 100 MB.
backup_need_kb() {   # <dev> <full:0|1>
    local sectors="$SYSTEM_SECTORS"
    [ "$2" = 1 ] && sectors="$(blockdev --getsz "$1")"
    echo $(( sectors / 2 + 102400 ))
}

# do_backup <dev> <outdir> <full:0|1>  ->  sets BACKUP_IMG
# full=1 reads the whole eMMC into <outdir>; full=0 only LBA 0 up to SYNLINK
# (the system: boot chain, kernel, recovery, rootfs, oem). Writes to a
# .partial first, so an interrupted read never leaves a file that looks done.
do_backup() {
    local dev="$1" outdir="$2" full="$3" sectors what kind stamp img
    if [ "$full" = 1 ]; then
        sectors="$(blockdev --getsz "$dev")"; what="full"
    else
        sectors="$SYSTEM_SECTORS"; what="system"
    fi
    kind="$(rootfs_kind "$dev")"
    stamp="$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$outdir"
    img="$outdir/$stamp-synlink-$what.img"
    BACKUP_PARTIAL="$img.partial"
    if [ "$full" = 1 ]; then
        step "Backing up everything on the SynLink ($(gb "$sectors"))"
        info "This includes your photos and videos. It usually takes about an hour."
    else
        step "Backing up the SynLink's firmware ($(gb "$sectors"))"
        warn "Your photos and videos are NOT included (--system-only)."
        info "It usually takes 10 to 20 minutes."
    fi
    info "The SynLink is only read, not changed. Leave it plugged in until this"
    info "script says FINISHED."
    info "Saving to: $img"
    echo
    local sha
    sha="$(progress copy --label "Copying " --count $((sectors * 512)) "$dev" "$BACKUP_PARTIAL")" \
        || die "the copy from the SynLink failed"
    [ "$(stat -L -c %s "$BACKUP_PARTIAL")" = $((sectors * 512)) ] || die "backup is short"
    # The failure this replaces: rockusb loaders return 0xCC filler past
    # 32 MiB. Make sure the rootfs superblock is real before trusting it.
    local magic
    magic="$(dd if="$BACKUP_PARTIAL" bs=512 skip=$((P6_START + 2)) count=1 status=none | od -An -tx1 -j56 -N2 | tr -d ' ')"
    [ "$magic" = 53ef ] || die "the rootfs in the backup has no ext4 superblock - not a usable backup"
    # Spot-check: re-read 8 chunks from the device and compare.
    local i off
    for i in 1 2 3 4 5 6 7 8; do
        off=$(( (sectors / 9) * i ))
        cmp -s <(dd if="$dev" bs=512 skip="$off" count=2048 status=none) \
               <(dd if="$BACKUP_PARTIAL" bs=512 skip="$off" count=2048 status=none) \
            || die "backup differs from the device at sector $off"
    done
    # The saved file must hold exactly what was read from the SynLink.
    [ "$(progress hash --label "Checking" "$BACKUP_PARTIAL")" = "$sha" ] \
        || die "the saved file does not match what was read from the SynLink (disk problem on this computer?)"
    mv "$BACKUP_PARTIAL" "$img"; BACKUP_PARTIAL=""
    echo "$sha  $(basename "$img")" > "$img.sha256"
    {
        echo "Sky-Watcher SynLink (RK3566) eMMC backup - $what region"
        echo "date:       $(date -Iseconds)"
        echo "image:      $(basename "$img")"
        echo "sha256:     $(cut -c1-64 "$img.sha256")"
        echo "covers:     LBA 0..$((sectors - 1)) of $(blockdev --getsz "$dev") (512-byte sectors)"
        echo "rootfs:     $kind ($( [ "$kind" = stock ] && echo "restorable stock firmware" || echo "NOT stock firmware"))"
        echo "method:     maskrom -> UMS boot-mode loader -> stock U-Boot 'ums mmc 0' -> copy"
        echo "checked:    size, rootfs ext4 superblock, 8 chunks re-read from the device,"
        echo "            saved file re-read against the sha256 of the data as copied"
        echo "restore:    sudo scripts/restore-stock --image $(basename "$img")"
        echo
        sfdisk -d "$dev" 2>/dev/null | sed -n '/^label/,$p'
    } > "${img%.img}.info.txt"
    sync "$img.sha256" "${img%.img}.info.txt" 2>/dev/null || true
    give_back "$outdir"
    BACKUP_IMG="$img"
    ok "backup saved and checked: $(basename "$img")"
}

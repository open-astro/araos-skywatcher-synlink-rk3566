#!/bin/bash
set -e

# Set up a Debian Trixie rootfs for the Sky-Watcher SynLink (RK3566).
#
# Kernel: Armbian 26.8.1 6.18.43-current-rockchip64 (pinned, SHA256 checked),
#         the same package the p3 boot image is built from
#         (scripts/build/synlink-boot-image.sh). Its modules go in here.
# Firmware: the AP6256 WiFi/BT blobs, taken from the stock SynLink system
#         image (the only donor; nothing else is copied from it).
#
# Fleet-standard parts (hostname, user, SSH, NetworkManager, hotspot SSID,
# mDNS, time, regdb, AlpacaBridge, machine-id) match the ASIAIR Plus
# mainline build; the comments there explain each in full.
#
# Prerequisites:
#   - Trixie rootfs created via debootstrap at $ROOTFS (see README)
#   - Stock SynLink system image (a scripts/backup image, starts at LBA 0),
#     or AP6256_FIRMWARE_DIR: a folder with the three AP6256 files, e.g. copied
#     from /usr/lib/firmware of a released AraOS SynLink image
#
# Usage: sudo scripts/build/rootfs-setup.sh
# Env:   ROOTFS, STOCK_SYSTEM_IMG, AP6256_FIRMWARE_DIR,
#        ARMBIAN_KERNEL_DEB (skip the download)

REPODIR="$(cd "$(dirname "$0")/../.." && pwd)"
BASEDIR="$(dirname "$REPODIR")"
ROOTFS="${ROOTFS:-$BASEDIR/synlink-rootfs}"
STOCK_SYSTEM_IMG="${STOCK_SYSTEM_IMG:-$HOME/SynLink/synlink-rk3566-factory-system-ums.img}"
[ -n "${SUDO_USER:-}" ] && STOCK_SYSTEM_IMG="${STOCK_SYSTEM_IMG/#\/root/$(getent passwd "$SUDO_USER" | cut -d: -f6)}"

MAINLINE_KVER="6.18.43-current-rockchip64"
MAINLINE_DEB_NAME="linux-image-current-rockchip64_26.8.1_arm64__6.18.43-S7b92-D16a2-P2f29-C40fc-H2153-HK01ba-Vc222-Be92d-R448a.deb"
MAINLINE_DEB_URL="https://apt.armbian.com/pool/main/l/linux-6.18.43/$MAINLINE_DEB_NAME"
MAINLINE_DEB_SHA256="cb29003f4a1ae5b9394d6c9dda9271d5295fc7838312d23700de947ef77a3764"
# The stock AP6256 files (stock firmware 1.0.6), whichever way they get here.
AP6256_SHA256="65183113c24d45b3e7d897016dbf27a0ead6b1da0f52bbe231c8c94dc808db69  fw_bcm43456c5_ag.bin
7c2d9f186371e4863b96ce372d4e885299358dde84063d97f268dccb856cb49e  nvram_ap6256.txt
26edc9ccddee26f30e0902e56f28bd22d3c7a289983adfd2f39036dcde7c83ee  BCM4345C5.hcd"
# brcmfmac tries the board-specific name first: the DT's first compatible.
DT_COMPAT="skywatcher,synlink-rk3566"

echo "Base directory: $BASEDIR"
echo "Rootfs:         $ROOTFS"
if [ -n "${AP6256_FIRMWARE_DIR:-}" ]; then
    echo "Firmware from:  $AP6256_FIRMWARE_DIR"
else
    echo "Stock image:    $STOCK_SYSTEM_IMG"
fi

[ "$(id -u)" = 0 ] || { echo "ERROR: run as root (sudo)"; exit 1; }
if [ ! -d "$ROOTFS/etc" ]; then
    echo "ERROR: Rootfs not found at $ROOTFS"
    echo "Run debootstrap first."
    exit 1
fi
[ -n "${AP6256_FIRMWARE_DIR:-}" ] || [ -f "$STOCK_SYSTEM_IMG" ] \
    || { echo "ERROR: stock system image not found: $STOCK_SYSTEM_IMG (or set AP6256_FIRMWARE_DIR)"; exit 1; }

echo "=== Setting up SynLink Debian rootfs ==="

# --- Kernel package (fetch + verify before anything is mounted) ---
if [ -z "${ARMBIAN_KERNEL_DEB:-}" ]; then
    KCACHE="$BASEDIR/asiair-kernel-cache"   # shared with the ASIAIR Plus build
    mkdir -p "$KCACHE"
    ARMBIAN_KERNEL_DEB="$KCACHE/$MAINLINE_DEB_NAME"
    if [ ! -f "$ARMBIAN_KERNEL_DEB" ]; then
        echo "Downloading Armbian kernel $MAINLINE_KVER..."
        curl -fL --retry 3 -o "$ARMBIAN_KERNEL_DEB.part" "$MAINLINE_DEB_URL"
        mv "$ARMBIAN_KERNEL_DEB.part" "$ARMBIAN_KERNEL_DEB"
    fi
fi
echo "$MAINLINE_DEB_SHA256  $ARMBIAN_KERNEL_DEB" | sha256sum -c --quiet \
    || { echo "ERROR: $ARMBIAN_KERNEL_DEB failed its SHA256 check"; exit 1; }

# --- Stock rootfs (firmware donor), read-only ---
# The UMS capture is the eMMC from LBA 0, GPT included, but it stops before
# the SYNLINK partition, so the kernel rejects its GPT (partitions run past
# the end). Read the 'rootfs' entry from the primary GPT here and attach just
# that range read-only. noload: the stock OS is always power-cut while
# mounted, so its journal usually needs a replay that a read-only device
# can't take; the firmware files are long settled.
# Skipped when AP6256_FIRMWARE_DIR provides the files.
STOCKMNT=""; STOCKLOOP=""
if [ -z "${AP6256_FIRMWARE_DIR:-}" ]; then
read -r P_FIRST P_LAST < <(python3 -I - "$STOCK_SYSTEM_IMG" << 'PY'
import struct, sys
with open(sys.argv[1], 'rb') as f:
    f.seek(512); h = f.read(92)
    assert h[:8] == b'EFI PART', 'no GPT header at LBA 1'
    ent_lba, n, size = struct.unpack_from('<QII', h, 72)
    f.seek(ent_lba * 512); t = f.read(n * size)
for i in range(n):
    e = t[i*size:(i+1)*size]
    if e[56:128].decode('utf-16-le').rstrip('\0') == 'rootfs':
        print(*struct.unpack_from('<QQ', e, 32)); break
PY
) || true   # no output (no rootfs entry): read hits EOF; the check below explains
[ -n "${P_FIRST:-}" ] || { echo "ERROR: no 'rootfs' partition in $STOCK_SYSTEM_IMG"; exit 1; }
STOCKMNT="$(mktemp -d /tmp/synlink-stock-rootfs.XXXXXX)"
STOCKLOOP="$(/usr/sbin/losetup -f --show -r -o $((P_FIRST * 512)) \
    --sizelimit $(((P_LAST - P_FIRST + 1) * 512)) "$STOCK_SYSTEM_IMG")"
fi

# --- Bind mounts for chroot ---
# ALWAYS undone on exit, error included: a leftover $ROOTFS/dev bind mount is
# catastrophic - a later "rm -rf $ROOTFS" would descend into the real /dev.
cleanup() {
    umount -l "$ROOTFS/sys" "$ROOTFS/proc" "$ROOTFS/dev/pts" "$ROOTFS/dev" 2>/dev/null || true
    if [ -n "$STOCKMNT" ]; then
        umount "$STOCKMNT" 2>/dev/null || true
        rmdir "$STOCKMNT" 2>/dev/null || true
    fi
    if [ -n "$STOCKLOOP" ]; then /usr/sbin/losetup -d "$STOCKLOOP" 2>/dev/null || true; fi
}
trap cleanup EXIT

if [ -n "${AP6256_FIRMWARE_DIR:-}" ]; then
    FW_WIFI="$AP6256_FIRMWARE_DIR/fw_bcm43456c5_ag.bin"
    FW_NVRAM="$AP6256_FIRMWARE_DIR/nvram_ap6256.txt"
    FW_BT="$AP6256_FIRMWARE_DIR/BCM4345C5.hcd"
else
    mount -o ro,noload "$STOCKLOOP" "$STOCKMNT"
    FW_WIFI="$STOCKMNT/lib/firmware/fw_bcm43456c5_ag.bin"
    FW_NVRAM="$STOCKMNT/lib/firmware/nvram_ap6256.txt"
    FW_BT="$STOCKMNT/lib/firmware/bcm_bt/BCM4345C5.hcd"
fi
for f in "$FW_WIFI" "$FW_NVRAM" "$FW_BT"; do
    [ -f "$f" ] || { echo "ERROR: AP6256 firmware file missing: $f"; exit 1; }
    grep -qxF "$(sha256sum < "$f" | cut -c1-64)  $(basename "$f")" <<< "$AP6256_SHA256" \
        || { echo "ERROR: $f is not the tested stock file (sha256 differs)"; exit 1; }
done

mount --bind /dev "$ROOTFS/dev"
mount --bind /dev/pts "$ROOTFS/dev/pts"
mount --bind /proc "$ROOTFS/proc"
mount --bind /sys "$ROOTFS/sys"
cp /usr/bin/qemu-aarch64-static "$ROOTFS/usr/bin/" 2>/dev/null || true

# --- DNS resolver ---
# Before any chroot apt-get: a fresh debootstrap target has no resolv.conf.
# Also the image's runtime resolver config.
cat > "$ROOTFS/etc/resolv.conf" << 'EOF'
nameserver 8.8.8.8
nameserver 1.1.1.1
EOF

chroot "$ROOTFS" /bin/bash -c "apt-get update -qq" \
    || echo "WARNING: apt-get update failed; safety-net package installs may fail"

# --- Hostname (fleet: every image is 'openastro') ---
echo "openastro" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/hosts" << 'EOF'
127.0.0.1	localhost
127.0.1.1	openastro

::1		localhost ip6-localhost ip6-loopback
ff02::1		ip6-allnodes
ff02::2		ip6-allrouters
EOF

# --- fstab (stock SynLink partition layout) ---
# By GPT partition name; the names are the same on every unit.
#   rootfs  (p6, 12 GiB)  /         this image; grown to fill p6 on first boot
#   oem     (p7)          -         UMa's factory-restore data, left untouched
#   SYNLINK (p8, ~46 GB)  /mnt/data exFAT capture store, also what the USB-C
#                                   port exports (openastro-usb-storage).
#                                   noauto: Ara mounts it itself to save frames
#                                   there, and refuses it while it is mounted
#                                   anywhere else. By hand: sudo mount /mnt/data
# x-systemd.growfs: rootfs-image.sh makes a 4 GiB filesystem, written raw into
# the 12 GiB p6; systemd-growfs-root resizes it online on first boot.
cat > "$ROOTFS/etc/fstab" << 'EOF'
# <file system>      <mount point>  <type>  <options>                                       <dump> <pass>
PARTLABEL=rootfs     /              ext4    defaults,noatime,x-systemd.growfs               0      1
PARTLABEL=SYNLINK    /mnt/data      exfat   uid=1000,gid=1000,umask=0022,noatime,nofail,noauto  0   0
EOF
mkdir -p "$ROOTFS/mnt/data"

# --- Locale ---
chroot "$ROOTFS" /bin/bash -c "echo 'en_US.UTF-8 UTF-8' > /etc/locale.gen && locale-gen"

# --- Root password + user ---
# Fleet defaults, the same on every AraOS image (astro/astro, in sudo; root
# password astro with SSH root login off, see sshd below). Changing them, e.g.
# a forced first-boot password change, is a fleet-wide decision, not a
# SynLink one. Users change the password with passwd.
chroot "$ROOTFS" /bin/bash -c "echo 'root:astro' | chpasswd"
chroot "$ROOTFS" /bin/bash -c "id astro >/dev/null 2>&1 || useradd -m -s /bin/bash -G sudo astro"
chroot "$ROOTFS" /bin/bash -c "echo 'astro:astro' | chpasswd"
for g in dialout plugdev audio video netdev gpio i2c spi; do
    chroot "$ROOTFS" /bin/bash -c "getent group $g >/dev/null && usermod -aG $g astro" || true
done

# --- SSH (unique host keys per unit, made on first boot) ---
chroot "$ROOTFS" /bin/bash -c "systemctl enable ssh"
mkdir -p "$ROOTFS/etc/ssh/sshd_config.d"
cat > "$ROOTFS/etc/ssh/sshd_config.d/openastro.conf" << 'EOF'
PasswordAuthentication yes
PermitRootLogin no
EOF
rm -f "$ROOTFS/etc/ssh/ssh_host_"*
cat > "$ROOTFS/etc/systemd/system/openastro-sshkeys.service" << 'EOF'
[Unit]
Description=Generate SSH host keys on first boot
Before=ssh.service
ConditionPathExists=!/etc/ssh/ssh_host_ed25519_key

[Service]
Type=oneshot
ExecStart=/usr/bin/ssh-keygen -A

[Install]
WantedBy=multi-user.target
EOF
mkdir -p "$ROOTFS/etc/systemd/system/ssh.service.d"
cat > "$ROOTFS/etc/systemd/system/ssh.service.d/openastro.conf" << 'EOF'
[Unit]
After=openastro-sshkeys.service
Wants=openastro-sshkeys.service
EOF
chroot "$ROOTFS" /bin/bash -c "systemctl enable openastro-sshkeys"

# --- Persistent journald ---
chroot "$ROOTFS" /bin/bash -c "install -d -m 2755 -g systemd-journal /var/log/journal"

# --- ZWO HID udev rule (EAF/EFW: USB HID, idVendor 03c3) ---
cat > "$ROOTFS/etc/udev/rules.d/70-openastro-zwo-hid.rules" << 'EOF'
SUBSYSTEM=="hidraw", ATTRS{idVendor}=="03c3", GROUP="plugdev", MODE="0666"
KERNEL=="hiddev*", ATTRS{idVendor}=="03c3", GROUP="plugdev", MODE="0666"
EOF

# --- Per-board hotspot SSID (OpenAstro-XXXX from the wlan0 MAC) ---
# Same script as the ASIAIR Plus: suffixes the NM hotspot keyfile (written at
# flash time) once; gives up after 3 boots without a wlan0.
cat > "$ROOTFS/usr/local/sbin/openastro-ssid" << 'EOF'
#!/bin/sh
set -e
STAMP=/var/lib/openastro/ssid-set
KEYFILE=/etc/NetworkManager/system-connections/openastro-ap.nmconnection
[ -e "$STAMP" ] && exit 0
[ -f "$KEYFILE" ] || exit 0
ATTEMPTS=/var/lib/openastro/ssid-attempts
mkdir -p /var/lib/openastro
n=$(cat "$ATTEMPTS" 2>/dev/null || echo 0)
case "$n" in *[!0-9]*|'') n=0 ;; esac
if [ "$n" -ge 3 ]; then exit 0; fi
i=0
while [ ! -e /sys/class/net/wlan0/address ] && [ "$i" -lt 120 ]; do
    sleep 0.5; i=$((i + 1))
done
if [ ! -e /sys/class/net/wlan0/address ]; then
    echo $((n + 1)) > "$ATTEMPTS"
    exit 0
fi
rm -f "$ATTEMPTS"
SUFFIX=$(tr -d ':\n' < /sys/class/net/wlan0/address | tail -c 4 | tr 'a-f' 'A-F')
[ -n "$SUFFIX" ] || exit 0
sed -i "s/^ssid=.*/ssid=OpenAstro-$SUFFIX/; s/^id=.*/id=OpenAstro-$SUFFIX/" "$KEYFILE"
mkdir -p /var/lib/openastro
touch "$STAMP"
EOF
chmod 755 "$ROOTFS/usr/local/sbin/openastro-ssid"
cat > "$ROOTFS/etc/systemd/system/openastro-ssid.service" << 'EOF'
[Unit]
Description=Set per-board OpenAstro hotspot SSID
Before=NetworkManager.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/openastro-ssid

[Install]
WantedBy=multi-user.target
EOF
chroot "$ROOTFS" /bin/bash -c "systemctl enable openastro-ssid"

# --- Saved WiFi before the hotspot at boot ---
# Both use wlan0, and NetworkManager started the hotspot before it had tried a
# saved network, so the unit didn't rejoin it after a reboot. See the script.
install -m 755 "$REPODIR/scripts/build/openastro-hotspot-hold" \
    "$ROOTFS/usr/local/sbin/openastro-hotspot-hold"
cat > "$ROOTFS/etc/systemd/system/openastro-hotspot-hold.service" << 'EOF'
[Unit]
Description=OpenAstro: hold the hotspot while a saved WiFi network connects
After=local-fs.target openastro-ssid.service
Before=NetworkManager.service

[Service]
Type=oneshot
ExecStart=-/usr/local/sbin/openastro-hotspot-hold prepare

[Install]
WantedBy=multi-user.target
EOF
cat > "$ROOTFS/etc/systemd/system/openastro-hotspot-release.service" << 'EOF'
[Unit]
Description=OpenAstro: start the hotspot if no saved WiFi network connects
After=NetworkManager.service openastro-hotspot-hold.service
Wants=NetworkManager.service

[Service]
Type=exec
ExecStart=/usr/local/sbin/openastro-hotspot-hold release
ExecStopPost=-/usr/local/sbin/openastro-hotspot-hold unhold
RuntimeMaxSec=180
Restart=on-failure
RestartSec=1

[Install]
WantedBy=multi-user.target
EOF
chroot "$ROOTFS" /bin/bash -c "systemctl enable openastro-hotspot-hold openastro-hotspot-release"

# --- NetworkManager (manages every interface; Ethernet dongles get DHCP) ---
chroot "$ROOTFS" /bin/bash -c "systemctl enable NetworkManager"
mkdir -p "$ROOTFS/etc/NetworkManager/conf.d"
cat > "$ROOTFS/etc/NetworkManager/conf.d/20-openastro-wifi.conf" << 'EOF'
[connection]
wifi.powersave=2

[device]
wifi.scan-rand-mac-address=no
EOF

# --- Network/WiFi packages (normally from the debootstrap --include list) ---
# dnsmasq-base: hotspot DHCP. polkitd: NM authorizes AlpacaBridge through it.
# wpasupplicant: NM can't drive any WiFi device without it. iw: diagnostics.
for pkg in dnsmasq-base polkitd wireless-regdb iw wpasupplicant; do
    if ! chroot "$ROOTFS" dpkg -s "$pkg" >/dev/null 2>&1; then
        echo "Installing $pkg..."
        chroot "$ROOTFS" /bin/bash -c "DEBIAN_FRONTEND=noninteractive apt-get install -y $pkg" \
            || echo "WARNING: could not install $pkg."
    fi
done

# --- exFAT tools ---
# Ara checks (fsck.exfat) and formats (mkfs.exfat) the exFAT SYNLINK partition
# and USB drives with these; the kernel driver alone can only mount them.
if ! chroot "$ROOTFS" dpkg -s exfatprogs >/dev/null 2>&1; then
    echo "Installing exfatprogs..."
    chroot "$ROOTFS" /bin/bash -c "DEBIAN_FRONTEND=noninteractive apt-get install -y exfatprogs" \
        || echo "WARNING: could not install exfatprogs."
fi

# --- Time sync ---
if ! chroot "$ROOTFS" dpkg -s systemd-timesyncd >/dev/null 2>&1; then
    chroot "$ROOTFS" /bin/bash -c "DEBIAN_FRONTEND=noninteractive apt-get install -y systemd-timesyncd" \
        || echo "WARNING: could not install systemd-timesyncd."
fi
chroot "$ROOTFS" /bin/bash -c "systemctl enable systemd-timesyncd" || true

# The RK809 RTC has no backup cell on the SynLink either (the stock rootfs
# came back with 2017 timestamps after power-off) and rtc_rk808 is a module
# that would pull the clock back to 2017 after systemd restored the saved
# time. Same fix as the ASIAIR Plus: blacklist it, and start no earlier than
# the image build time.
mkdir -p "$ROOTFS/etc/modprobe.d"
cat > "$ROOTFS/etc/modprobe.d/openastro-no-rtc.conf" << 'EOF'
# OpenAstro: the RK809 RTC has no backup battery and resets to 2017 on power
# loss; its hctosys would pull the clock back past systemd-timesyncd's saved
# time. Blacklist stops udev autoload only; "modprobe rtc_rk808" still works.
blacklist rtc_rk808
EOF
touch "$ROOTFS/usr/lib/clock-epoch"

# --- mDNS (openastro.local) + resolving other .local names ---
for pkg in avahi-daemon libnss-mdns; do
    if ! chroot "$ROOTFS" dpkg -s "$pkg" >/dev/null 2>&1; then
        echo "Installing $pkg..."
        chroot "$ROOTFS" /bin/bash -c "DEBIAN_FRONTEND=noninteractive apt-get install -y $pkg" \
            || echo "WARNING: could not install $pkg."
    fi
done
chroot "$ROOTFS" /bin/bash -c "systemctl enable avahi-daemon" || true
if ! grep -qE '^hosts:.*mdns4' "$ROOTFS/etc/nsswitch.conf"; then
    sed -i -E 's/^(hosts:.*[[:space:]])dns([[:space:]]|$)/\1mdns4_minimal [NOTFOUND=return] dns\2/' "$ROOTFS/etc/nsswitch.conf"
fi
grep -qE '^hosts:.*mdns4' "$ROOTFS/etc/nsswitch.conf" \
    || echo "WARNING: could not add mdns4_minimal to nsswitch.conf; .local lookups from the unit will fail."
install -m 755 "$REPODIR/scripts/build/openastro-hostname-sync" \
    "$ROOTFS/usr/local/sbin/openastro-hostname-sync"
cat > "$ROOTFS/etc/systemd/system/openastro-hostname-sync.path" << 'EOF'
[Unit]
Description=OpenAstro: watch /etc/hostname for changes

[Path]
PathChanged=/etc/hostname

[Install]
WantedBy=multi-user.target
EOF
cat > "$ROOTFS/etc/systemd/system/openastro-hostname-sync.service" << 'EOF'
[Unit]
Description=OpenAstro: follow a hostname change (/etc/hosts, mDNS)

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/openastro-hostname-sync
EOF
chroot "$ROOTFS" /bin/bash -c "systemctl enable openastro-hostname-sync.path" >/dev/null 2>&1

# --- Bluetooth ---
# hci_bcm attaches the AP6256 BT core from the device tree (uart1, verified
# on the SynLink 2026-12-19) and loads brcm/BCM4345C5.hcd. This unit's chip
# reports its own programmed address; openastro-bt-addr only steps in if a
# chip comes up unconfigured with Broadcom's default address.
if ! chroot "$ROOTFS" dpkg -s bluez >/dev/null 2>&1; then
    echo "Installing bluez..."
    chroot "$ROOTFS" /bin/bash -c "DEBIAN_FRONTEND=noninteractive apt-get install -y bluez" \
        || echo "WARNING: could not install bluez - Bluetooth will not work."
fi
chroot "$ROOTFS" /bin/bash -c "systemctl enable bluetooth" || true
install -m 755 "$REPODIR/scripts/build/openastro-bt-addr" \
    "$ROOTFS/usr/local/sbin/openastro-bt-addr"
cat > "$ROOTFS/etc/systemd/system/openastro-bt-addr.service" << 'EOF'
[Unit]
Description=OpenAstro: set the per-unit Bluetooth address
Wants=sys-subsystem-bluetooth-devices-hci0.device
After=sys-subsystem-bluetooth-devices-hci0.device

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/openastro-bt-addr apply

[Install]
WantedBy=bluetooth.target
EOF
chroot "$ROOTFS" /bin/bash -c "systemctl enable openastro-bt-addr.service" >/dev/null 2>&1

# --- Kernel modules (Armbian 6.18.43) ---
# /lib is a symlink to usr/lib on Trixie; copy into the real directory.
echo "Installing Armbian $MAINLINE_KVER modules..."
mkdir -p "$ROOTFS/usr/lib/modules"
rm -rf "$ROOTFS/usr/lib/modules/"*
KX="$(mktemp -d)"
dpkg-deb -x "$ARMBIAN_KERNEL_DEB" "$KX"
cp -a "$KX/lib/modules/$MAINLINE_KVER" "$ROOTFS/usr/lib/modules/"
rm -f "$ROOTFS/usr/lib/modules/$MAINLINE_KVER/build" "$ROOTFS/usr/lib/modules/$MAINLINE_KVER/source"
# config + System.map for tooling (the kernel boots from p3, not /boot)
mkdir -p "$ROOTFS/boot"
cp "$KX/boot/config-$MAINLINE_KVER" "$KX/boot/System.map-$MAINLINE_KVER" "$ROOTFS/boot/"
rm -rf "$KX"
chroot "$ROOTFS" depmod -a "$MAINLINE_KVER"

# --- AP6256 firmware (from the stock rootfs) ---
# Only the three blobs mainline needs; /usr/lib/firmware is otherwise left to
# Debian (regulatory.db from wireless-regdb stays). brcmfmac looks for
# brcm/brcmfmac43456-sdio.<DT compatible>.{bin,txt} first, then the generic
# name; hci_bcm looks for brcm/BCM4345C5.hcd. Verified on the SynLink
# 2026-12-19 (firmware 7.45.96.27, 2.4 + 5 GHz scan; BT 5.0).
echo "Installing AP6256 firmware..."
FW="$ROOTFS/usr/lib/firmware"
mkdir -p "$FW/brcm"
install -m 644 "$FW_WIFI"  "$FW/fw_bcm43456c5_ag.bin"
install -m 644 "$FW_NVRAM" "$FW/nvram_ap6256.txt"
install -m 644 "$FW_BT"    "$FW/BCM4345C5.hcd"
# Keep the stock nvram as is, ccode=DE included: under ccode=US (rev 0) this
# firmware never beacons on 5 GHz, so the 5 GHz hotspot is invisible. The
# country the user picks goes to the kernel regdom (cfg80211), not the nvram.
for n in brcmfmac43456-sdio "brcmfmac43456-sdio.$DT_COMPAT"; do
    ln -sf ../fw_bcm43456c5_ag.bin "$FW/brcm/$n.bin"
    ln -sf ../nvram_ap6256.txt     "$FW/brcm/$n.txt"
done
ln -sf ../BCM4345C5.hcd "$FW/brcm/BCM4345C5.hcd"

# --- Wireless regulatory database ---
# The Armbian kernel trusts only the upstream-signed regulatory.db, not
# Debian's default (see the ASIAIR Plus build for the full story).
chroot "$ROOTFS" update-alternatives --set regulatory.db /lib/firmware/regulatory.db-upstream
for f in regulatory.db regulatory.db.p7s; do
    chroot "$ROOTFS" test -s "/lib/firmware/$f" \
        || { echo "ERROR: /lib/firmware/$f missing (wireless-regdb)."; exit 1; }
done
echo "options cfg80211 ieee80211_regdom=US" > "$ROOTFS/etc/modprobe.d/openastro-regdom.conf"

# --- USB-C storage drive (SYNLINK partition, read-only) ---
# Replaces the stock otg.sh, which fails on this kernel.
install -m 755 "$REPODIR/scripts/build/openastro-usb-storage" \
    "$ROOTFS/usr/local/sbin/openastro-usb-storage"
cat > "$ROOTFS/etc/systemd/system/openastro-usb-storage.service" << 'EOF'
[Unit]
Description=OpenAstro: USB-C storage drive (SYNLINK partition, read-only)
# Wait for udev's by-partlabel link: nothing in local-fs.target waits for the
# SYNLINK partition (lost the race on a warm reboot, 2026-12-20).
Wants=dev-disk-by\x2dpartlabel-SYNLINK.device
After=dev-disk-by\x2dpartlabel-SYNLINK.device
After=systemd-modules-load.service systemd-udevd.service local-fs.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/openastro-usb-storage start
ExecStop=/usr/local/sbin/openastro-usb-storage stop

[Install]
WantedBy=multi-user.target
EOF
chroot "$ROOTFS" /bin/bash -c "systemctl enable openastro-usb-storage.service" >/dev/null 2>&1

# --- Backup GPT ---
install -m 755 "$REPODIR/scripts/build/openastro-gpt-backup" \
    "$ROOTFS/usr/local/sbin/openastro-gpt-backup"
cat > "$ROOTFS/etc/systemd/system/openastro-gpt-backup.service" << 'EOF'
[Unit]
Description=OpenAstro: sync the eMMC backup GPT with the primary
ConditionVirtualization=!container
After=local-fs.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/openastro-gpt-backup
PrivateTmp=yes

[Install]
WantedBy=multi-user.target
EOF
chroot "$ROOTFS" /bin/bash -c "systemctl enable openastro-gpt-backup.service" >/dev/null 2>&1

# --- AlpacaBridge (from apt.openastro.net) ---
# Pinned so a rebuild ships a known version. The board needs 7.0.0 or newer: it
# has the SynLink Switch (dew heaters, input voltage, temperature probe) and
# 99-skywatcher-synlink-pwm.rules. openastro.list always lists "main" only. If
# a beta is pinned (ALPACABRIDGE_VERSION=<ver>~beta<n>), a
# second source file adds the repo's "beta" component: the file AlpacaBridge's
# own Stable/Beta switch writes and removes, so its web page shows Beta and
# choosing Stable works. Empty = the newest stable.
# INSTALL_ALPACABRIDGE=no skips.
INSTALL_ALPACABRIDGE="${INSTALL_ALPACABRIDGE:-yes}"
ALPACABRIDGE_VERSION="${ALPACABRIDGE_VERSION-7.0.0}"
if [ "$INSTALL_ALPACABRIDGE" = yes ]; then
    echo "Configuring apt.openastro.net repository..."
    repo_ok=0
    mkdir -p "$ROOTFS/usr/share/keyrings"
    BETA_SOURCE="$ROOTFS/etc/apt/sources.list.d/alpacabridge-beta.sources"
    BETA_PIN="$ROOTFS/etc/apt/preferences.d/openastro-beta.pref"
    rm -f "$BETA_SOURCE" "$BETA_PIN"
    if curl -fsSL https://apt.openastro.net/repo/openastro-archive-keyring.gpg \
        | gpg --dearmor --yes -o "$ROOTFS/usr/share/keyrings/openastro-archive-keyring.gpg"; then
        # Only with the keyring: a source without its key would break apt on every unit.
        case "$ALPACABRIDGE_VERSION" in *~beta*)
            # Same text as AlpacaBridge's /usr/libexec/alpacabridge/set-update-channel.
            cat > "$BETA_SOURCE" << 'EOF'
Types: deb
URIs: https://apt.openastro.net
Suites: trixie
Components: beta
Architectures: arm64
Signed-By: /usr/share/keyrings/openastro-archive-keyring.gpg
EOF
            # The beta component also holds betas of Ara Server and Ara Guider. The
            # owner didn't ask for those, so only AlpacaBridge may come from it.
            # "Package: *" ranks the beta index, not each version in it: a stable
            # release is in both indexes and still installs from main.
            cat > "$BETA_PIN" << 'EOF'
# OpenAstro: take only AlpacaBridge from the beta packages, not Ara.
# Delete this file to get the Ara betas too while AlpacaBridge is set to Beta.
Package: *
Pin: release o=OpenAstro,c=beta
Pin-Priority: -1

Package: alpacabridge alpacabridge-dbgsym
Pin: release o=OpenAstro,c=beta
Pin-Priority: 500
EOF
            ;;
        esac
        if chroot "$ROOTFS" /bin/bash -c "
            echo \"deb [arch=\$(dpkg --print-architecture) signed-by=/usr/share/keyrings/openastro-archive-keyring.gpg] https://apt.openastro.net trixie main\" \
                > /etc/apt/sources.list.d/openastro.list
            apt-get update -qq
        "; then
            repo_ok=1
        else
            echo "WARNING: apt.openastro.net update failed"
        fi
    else
        echo "WARNING: could not fetch the apt.openastro.net keyring"
    fi
    if [ "$repo_ok" = 1 ]; then
        ab_pkg=alpacabridge
        [ -n "$ALPACABRIDGE_VERSION" ] && ab_pkg="alpacabridge=$ALPACABRIDGE_VERSION"
        echo "Installing AlpacaBridge ${ALPACABRIDGE_VERSION:-(latest)}..."
        if chroot "$ROOTFS" /bin/bash -c \
            "DEBIAN_FRONTEND=noninteractive apt-get install -y -qq $ab_pkg >/dev/null"; then
            echo "  AlpacaBridge $(chroot "$ROOTFS" dpkg-query -W -f='${Version}' alpacabridge) installed"
        else
            echo "WARNING: AlpacaBridge install failed; image will not ship AlpacaBridge"
        fi
    else
        echo "WARNING: apt.openastro.net unavailable; image will not ship AlpacaBridge"
    fi
fi

# --- Per-unit machine-id ---
# Ship /etc/machine-id EMPTY (not "uninitialized": that runs preset-all and
# enables systemd-networkd + wait-online). Must stay after every apt/dpkg step.
: > "$ROOTFS/etc/machine-id"
chmod 444 "$ROOTFS/etc/machine-id"
rm -f "$ROOTFS/var/lib/dbus/machine-id"
mkdir -p "$ROOTFS/var/lib/dbus"
ln -s /etc/machine-id "$ROOTFS/var/lib/dbus/machine-id"

# --- Required pieces ---
# The steps above warn and carry on so one run shows every problem at once;
# here the build stops if any of them failed. An image without WiFi, Bluetooth,
# mDNS, exFAT tools or AlpacaBridge looks fine until it is in the field.
missing=""
required="network-manager wpasupplicant dnsmasq-base polkitd wireless-regdb iw
          openssh-server systemd-timesyncd avahi-daemon libnss-mdns bluez exfatprogs"
[ "$INSTALL_ALPACABRIDGE" = yes ] && required="$required alpacabridge"
for pkg in $required; do
    chroot "$ROOTFS" dpkg -s "$pkg" >/dev/null 2>&1 || missing="$missing $pkg"
done
grep -qE '^hosts:.*mdns4' "$ROOTFS/etc/nsswitch.conf" || missing="$missing nsswitch-mdns4"
if [ -n "$missing" ]; then
    echo "ERROR: the rootfs is missing required pieces:$missing" >&2
    echo "       (see the WARNING lines above; usually no network in the chroot)" >&2
    exit 1
fi
echo "Required packages present: $(echo $required)"

# --- Cleanup ---
cleanup
trap - EXIT
rm -f "$ROOTFS/usr/bin/qemu-aarch64-static"
apt_cache="$ROOTFS/var/cache/apt/archives"
rm -f "$apt_cache"/*.deb

echo ""
echo "=== SynLink Debian rootfs setup complete ==="
echo "  Hostname: openastro"
echo "  User: astro / astro   Root: root / astro (SSH root login disabled)"
echo "  SSH: enabled, unique host keys generated on first boot"
echo "  Kernel modules: Armbian $MAINLINE_KVER"
echo "  Firmware: stock AP6256 (BCM43456 WiFi, BCM4345C5 BT)"
echo "  USB-C: SYNLINK partition as a read-only storage drive"
echo "  mDNS: avahi-daemon (openastro.local)"
echo ""
echo "Next: sudo scripts/build/rootfs-image.sh"

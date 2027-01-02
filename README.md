# AraOS for the Sky-Watcher SynLink

<img src="docs/araos-logo.png" alt="AraOS logo" width="240">

Support for the **Sky-Watcher SynLink Universal Astroimaging Controller** (SKU S30125, made by UMa) in AraOS.

> **Status: working, tested on hardware.** AraOS (Debian 13, mainline Linux 6.18) runs on the SynLink with Ethernet, WiFi, Bluetooth, the LEDs and the USB-C storage drive working, and AlpacaBridge **7.0.0** drives the board's dew heaters, input voltage and temperature probe as an Alpaca Switch. The images are on the [releases page](https://github.com/open-astro/araos-skywatcher-synlink-rk3566/releases); `scripts/install` downloads them for you. To build your own, see [`hardware/synlink-rk3566/mainline/README.md`](hardware/synlink-rk3566/mainline/README.md).
>
> **Back up the stock firmware first.** Sky-Watcher doesn't publish a firmware image you can download, so your own backup is the only way back to stock. `scripts/install` makes one for you if you haven't.

| | |
|---|---|
| SoC | Rockchip **RK3566** (4× Cortex-A55) |
| RAM | 4 GB LPDDR4 |
| Storage | 64 GB Samsung eMMC |
| WiFi / BT | AmPAK AP6256 (802.11ac + Bluetooth 5.0) |
| Stock OS | Ubuntu 22.04 + INDIGO 2.0 (UMa's `indigo_agent_unigo` drives the hardware) |
| Board | `PNSK-2612` |

Full hardware notes: [`hardware/synlink-rk3566/inventory.md`](hardware/synlink-rk3566/inventory.md).

---

## Back up the stock firmware

### How it works

Every Rockchip chip has a built-in USB recovery mode called **Maskrom**. The SynLink board has two labeled test pads for it. Shorting them while the unit powers on puts it into Maskrom. A Linux computer then sends the chip a small loader over USB-C that tells the SynLink's own U-Boot to start in **USB disk mode**: the whole eMMC shows up on the computer as an ordinary USB disk, and the script copies it. This doesn't need a password, a network connection or the Sky-Watcher app. (Rockchip's usual maskrom tools can't do this on the SynLink: they stop at 32 MB. Details in [`tools/ums-bootmode/README.md`](tools/ums-bootmode/README.md).)

The backup is **read-only**. Nothing on the SynLink is changed or erased.

`scripts/backup` does all of it on its own: it installs what it needs, finds or builds [rk-flashtool](https://github.com/open-astro/araos-zwo-asiair-plus-rk3568), waits for the device, checks it's a SynLink with the stock partition layout, reads it and verifies the copy. You only do two things by hand: short the pads, and on a VM, connect the USB device to the VM when it appears.

### What gets backed up

The eMMC is laid out like this. The backup covers all of it, **62.5 GB**, including the large partition where your photos and videos are stored:

| Partition | Size | What it is | Backed up |
|---|---|---|---|
| (loader area) | 8 MB | first-stage bootloader | ✅ |
| `uboot` | 4 MB | U-Boot | ✅ |
| `misc` | 4 MB | boot flags | ✅ |
| `boot` | 67 MB | kernel + device tree | ✅ |
| `recovery` | 67 MB | recovery system | ✅ |
| `backup` | 34 MB | | ✅ |
| `rootfs` | 12.9 GB | Ubuntu + INDIGO + the SynLink software | ✅ |
| `oem` | 134 MB | vendor settings | ✅ |
| `SYNLINK` | 49 GB | your images and videos (shows up as the USB drive) | ✅ (not with `--system-only`) |

Add `--system-only` to leave your photos and videos out. That copies 13.2 GB, is much faster, and is still enough to go back to the stock firmware. Only use it if you don't need the photos or have already copied them, because formatting the `SYNLINK` partition later erases them.

### What you need

- **A Linux computer or Linux VM** with a free USB port. The script uses `apt`, so Debian, Ubuntu, Raspberry Pi OS and similar work out of the box. A Linux VM on a Mac (VMware Fusion, Apple Silicon or Intel) is how this was developed and tested; see [Using a VM](#using-a-vm).
- **Disk space:** about **63 GB** free, or about **14 GB** with `--system-only`. Use `--output` to write to a bigger or external disk.
- **A USB-C data cable** (not a charge-only cable) from the SynLink's **USB-C port** to the computer.
- **The SynLink's 12 V power supply.**
- **The right size hex (Allen) key** for the case screws. They strip easily, so don't force them and don't overtighten them when you close the case.
- **Fine tweezers or a short jumper wire** to short the pads.
- **Optional: a multimeter** to double-check the pads first.

### Step 1: Get the scripts

```bash
git clone https://github.com/open-astro/araos-skywatcher-synlink-rk3566.git
cd araos-skywatcher-synlink-rk3566
```

### Step 2: Open the case and find the pads

Power the SynLink off and unplug everything. Open the case and work on a non-conductive surface.

Next to the large Rockchip chip there is a **row of 4 small gold pads** labeled **`MASKROOM`** (sic) on the left and **`RECOVERY`** on the right. A separate pair of pads labeled **`RESET`** sits above the chip.

![SynLink board: short pads 1 and 2, next to the MASKROOM label](hardware/synlink-rk3566/maskrom-pads.png)

Number the 4 pads 1 to 4 from left to right (the `MASKROOM` end is pad 1):

| Pad | What it is |
|---|---|
| **1** | Ground |
| **2** | **MASKROM** |
| 3 | Ground |
| 4 | RECOVERY |

**To enter Maskrom you short pads 1 and 2**, the two on the left. Don't use 3 and 4: that's the RECOVERY pair, which starts the stock bootloader instead, and the script won't accept it.

#### Optional: check the pads with a multimeter

Do this with the SynLink **unpowered**.

1. Set the meter to **continuity** (the beep symbol `)))`). Touch the probes together and check that it beeps.
2. Hold the black probe on the **outer metal ring of the 12 V power input jack**. That's ground. Don't use the USB-A port shells: on this board they don't read as ground.
3. Touch the red probe to each pad. **Pads 1 and 3 should beep** (ground), and **pads 2 and 4 should not**. Of the two RESET pads, the top one beeps.

If you see that pattern, shorting pads 1 and 2 only pulls the MASKROM line to ground, which is safe.

### Step 3: Start the script

Plug the USB-C cable into the SynLink and the computer, but **leave the SynLink powered off**. Then run:

```bash
sudo scripts/backup
```

The first run installs build tools and builds rk-flashtool, which takes about a minute. Then it prints the steps below and waits for the device.

### Step 4: Put the SynLink into Maskrom

1. **Short pads 1 and 2** with the tweezers and hold them there.
2. While holding, **turn the SynLink on** (12 V plugged in, power switch on).
3. **Keep holding until the computer sees the device**: a "Fuzhou Rockchip" USB device (`2207:350a`). On a VM, keep holding until VMware offers "Fuzhou Rockchip" to connect, connect it, and only then let go. Letting go after a fixed couple of seconds often isn't enough: the SynLink then boots its normal firmware and shows up as "SYNLINK Storage" / "Multifunction Composite Gadget" instead.

If nothing appears within a few seconds, short pads 1 and 2 again and, while holding, briefly short the two **RESET** pads.

In Maskrom the Linux system isn't running, so the power LED won't show its usual heartbeat. That's expected.

As soon as the computer sees the device (USB ID `2207:350a`), the script carries on by itself:

```
    OK SynLink found. You can let go of the pads now.

==> Opening the SynLink's storage as a USB disk
    waiting for the USB disk to appear (about 10 seconds)...
    OK storage connected: /dev/sdb (62.5 GB)
    OK it is a SynLink, with the expected partitions

==> Backing up everything on the SynLink (62.5 GB)
    Copying   [#####-------]  45%  28.1 of 62.5 GB  18 MB/s  about 32 min left
```

On a VM, connect the device to the VM **both** times it appears (once as "Fuzhou Rockchip", once as a USB disk). See [Using a VM](#using-a-vm).

The backup takes about **an hour** over USB 2.0, or roughly 10 to 20 minutes with `--system-only`. The script shows a percentage and the time left while it copies, then again while it checks the saved file. Leave the SynLink plugged in until it says **FINISHED**.

### Step 5: Done

When it says **FINISHED**, the script prints where the backup is and asks you to **power-cycle the SynLink** (unplug the 12 V power and plug it back in); it then boots its normal firmware. By default the backup goes in `synlink-backup/` inside this folder:

```
synlink-backup/
├── 20261220-160000-synlink-full.img          the backup
├── 20261220-160000-synlink-full.img.sha256   its checksum
└── 20261220-160000-synlink-full.info.txt     what's in it, partition table
```

Before it calls the backup done, the script checks that the image is the right size, that the rootfs in it is real (Rockchip's loaders pad unreadable areas with filler), re-reads 8 chunks from the device to compare, and reads the saved file back in full to check it holds exactly what was copied.

Close the case. The SynLink works exactly as before.

**Copy the three files somewhere safe off this machine**, such as an external drive or your main computer. If the VM's disk is ever lost, so is the backup. To check a copy later:

```bash
cd synlink-backup
sha256sum -c *-synlink-*.img.sha256
```

### Options

```
sudo scripts/backup [options]

  -o, --output DIR   where to write the backup (default: ./synlink-backup)
  --system-only      leave out your photos and videos (~13.2 GB instead of ~62.5 GB)
  --timeout SECS     how long to wait for the device each time (default 600)
  -y, --yes          don't ask before backing up a unit that already runs AraOS
```

To write straight to an external drive:

```bash
sudo scripts/backup --output /media/$USER/MyDrive/synlink-backup
```

### Get your photos out of a backup

`scripts/restore-stock` never writes to the `SYNLINK` partition, so it doesn't put photos back. Open the backup on a Linux computer and copy them out instead:

```bash
sudo mkdir -p /mnt/synlink-photos
sudo mount -o ro,loop,offset=$((25788416 * 512)) synlink-backup/20261220-160000-synlink-full.img /mnt/synlink-photos
```

Your files are then in `/mnt/synlink-photos`. When you're done, run `sudo umount /mnt/synlink-photos`.

---

## Install AraOS

> Tested on a real SynLink (2026-12-20): stock → backup → AraOS in one session, both partitions verified, AraOS booted in about 35 seconds with the hotspot up. The AlpacaBridge 7.0.0 Beta 4 image was installed and checked the same way on 2026-12-21, including the dew heaters and sensors through the SynLink Switch. The AlpacaBridge 7.0.0 image was installed on 2026-12-30: it started normally and rejoined home WiFi on 7 out of 7 restarts.

**Disk space:** have about **70 GB** free on the computer: about 63 GB for the full backup if you don't have one yet, and the rest for the AraOS download and a working copy of it. With `--system-only` about 20 GB is enough, but your photos and videos aren't backed up.

```bash
sudo scripts/install
```

It writes two partitions and nothing else: the AraOS kernel to `boot` (p3) and the AraOS Debian system to `rootfs` (p6). U-Boot, the rest of the boot chain, `oem` and your images in `SYNLINK` are left alone, so `scripts/restore-stock` can always put the stock firmware back.

1. It downloads the newest AraOS release from GitHub (pre-releases included) into `images/<tag>/`, checks each file against its sha256 and unpacks it; a second run reuses the download, even offline. `--release TAG` picks a release; `--boot` and `--rootfs` use images you built yourself instead (`../synlink-image/` from `scripts/build/`). Then it sets up the **WiFi hotspot** in a copy of the rootfs: SSID `OpenAstro-XXXX`, password `12345678`, country US, on 2.4 GHz channel 6 so every phone and laptop sees it (for 5 GHz, see [5 GHz hotspot](#5-ghz-hotspot)). Use `--no-wifi` to skip it, or `OPENASTRO_SSID` / `OPENASTRO_PSK` / `OPENASTRO_COUNTRY` to change it.
2. It waits for Maskrom ([Step 4](#step-4-put-the-synlink-into-maskrom)) and switches the SynLink to USB disk mode, exactly as the backup does.
3. **If there's no full backup in `synlink-backup/` yet** and the unit still runs the stock firmware, it backs up everything first, photos and videos included, in the same session (about an hour). An existing backup is never overwritten.
4. It writes both partitions and reads each one back to verify it, with a percentage and the time left for each pass. When it says **FINISHED**, power-cycle the SynLink.

After the first boot (about a minute): hostname `openastro`, user **astro / astro** (change it with `passwd`), `ssh astro@openastro.local` over Ethernet (a USB Ethernet adapter in a USB-A port) or the hotspot, and the `SYNLINK` partition shows up read-only over USB-C. AlpacaBridge is at `http://openastro.local:6800`.

> **Installed `v2026.12.21`?** (The installer shows the version it downloads.) Its update channel is set up wrong: do the [quick fix](#fix-the-update-channel-on-v20261221) once after the first boot. Newer images don't need it.

```
sudo scripts/install [options]

  --release TAG      install this release (default: the newest, pre-releases included)
  --boot IMG         your own boot image instead of a release (with --rootfs)
  --rootfs IMG       your own rootfs image instead of a release (with --boot)
  --backup-dir DIR   where backups live (default: ./synlink-backup)
  --system-only      leave your photos and videos out of the backup (~13.2 GB)
  --skip-backup      don't back up even if there's no backup (not recommended)
  --no-wifi          don't set up the WiFi hotspot
  --timeout SECS     how long to wait for the device each time (default 600)
  -y, --yes          don't ask for confirmation
```

---

## WiFi: what works on 2.4 GHz and 5 GHz

The SynLink has one WiFi radio. It can use either band, but it does one job at a time: run its own hotspot, or join your WiFi network.

| | 2.4 GHz | 5 GHz |
|---|---|---|
| **Run its own hotspot** | ✅ Yes. It starts this way after installing | ✅ Yes, after you [set your country](#5-ghz-hotspot) |
| **Join your WiFi network** | ✅ Yes | ✅ Yes |
| **Hotspot and your network at the same time** | ❌ No, it isn't reliable | ❌ No, not with one on each band either |
| **List nearby networks while the hotspot is on** | ✅ Yes | ✅ Yes |
| **Join a network that only allows WPA3** | ❌ No, set your router to WPA2 | ❌ No, set your router to WPA2 |
| **WiFi in general** | Reaches farther, slower (72 Mbit/s link in our test) | Shorter reach, faster (390 Mbit/s link in our test, joined to a network) |

✅ works, tested on a real SynLink · ❌ no

The SynLink can't see 6 GHz networks. If you have a WiFi 6E or 7 router, use its 2.4 or 5 GHz network.

**Which one should I use?**

- **At a dark site:** the 2.4 GHz hotspot. It reaches farther, and every phone and laptop can see it.
- **At home:** join your 5 GHz network if the signal is good where the SynLink sits, otherwise your 2.4 GHz network.
- **Hotspot and your network together:** connect the SynLink to your network with a USB Ethernet adapter and leave the hotspot on. If you saved a WiFi network before, press **Forget** next to it first. Otherwise the SynLink joins it after a restart and the hotspot stays off.

### WiFi: hotspot or your network, not both

- **Joined to a WiFi network** (2.4 or 5 GHz): the `OpenAstro-XXXX` hotspot is off. Reach the SynLink through that network at `http://openastro.local:6800`.
- **Hotspot on** (2.4 or 5 GHz, your choice in AlpacaBridge): the SynLink isn't on your WiFi network. Join the hotspot and open `http://172.24.1.1:6800`.
- **No saved network connects**, for example at a dark site: the hotspot is the fallback and comes back on.
- **Don't switch Personal Hotspot off before you join a network.** Joining turns the hotspot off for you, and it can still come back at a dark site. If you switch it off yourself, it stays off, also after a restart, and away from home you then need a USB Ethernet adapter to reach the SynLink.
- **If your phone says "Could not join: Load failed"**, the join may still have worked. The hotspot goes off as soon as the SynLink starts joining, and AlpacaBridge 7.0.0 can show that as an error. Wait a minute: if the hotspot doesn't come back, put your phone on your own WiFi network and open `http://openastro.local:6800`. AlpacaBridge 7.0.1 will fix the message.
- **After a wrong WiFi password**, press **Forget** next to the network before you try again. Otherwise AlpacaBridge uses the same wrong password without asking ([AlpacaBridge #4415](https://github.com/open-astro/AlpacaBridge/issues/4415)).
- **After a restart**, the SynLink looks for your saved network for about 30 seconds, then starts the hotspot if it can't join. With a wrong saved password, for example after you change it on your router, this takes about 90 seconds, and AlpacaBridge starts about a minute late. If your router comes on later than that, for example after a power cut, restart the SynLink or join the hotspot and pick your network in AlpacaBridge. (Images up to `v2026.12.27` don't wait and can start on the hotspot even with your router in range.)

### 5 GHz hotspot

**Only change the hotspot's name, password or band while the hotspot is on.** If you change them while the SynLink is joined to a WiFi network, AlpacaBridge saves the hotspot as off. It then stays off, also after a restart, until you turn **Personal Hotspot** on again ([AlpacaBridge #4414](https://github.com/open-astro/AlpacaBridge/issues/4414)).

1. In AlpacaBridge, open **Server Info**, find the **WiFi** card and choose your country, even if you're in the US. AlpacaBridge doesn't allow a 5 GHz hotspot without it.
2. Choose **5 GHz** for the hotspot. Your phone loses the connection for a moment; join the hotspot again.

The channel is picked from the hotspot's name, and you can't choose it in AlpacaBridge. An iPhone joined on channel 36 and on channel 149, one from each end of the range (2026-12-31).

If a device can't see the hotspot on 5 GHz, it may not support 5 GHz or that channel. Switch back to 2.4 GHz from another device or over Ethernet, or restart the SynLink so it joins your saved network.

### Hotspot security

The hotspot uses WPA2 after installing. In AlpacaBridge 7.0.0, any change to the hotspot (name, password, band, or turning it on or off) makes it accept the older, weaker WPA1 too. AlpacaBridge 7.0.1 will fix this, but it isn't out yet. Once you have it, and while the hotspot is on, tap the band you already use under **Personal Hotspot** and confirm, then join the hotspot again. Don't turn the hotspot off while you're connected through it.

---

## Software updates

Open `http://openastro.local:6800`, go to **Server Info** and find **Software Update**. **Update channel** says which AlpacaBridge versions the SynLink is offered (nothing updates until you press **Install Update**):

- **Stable** gives finished versions only. Images with AlpacaBridge 7.0.0 come set to this.
- **Beta** also gives test versions. The images `v2026.12.21` and `v2026.12.27` came with a beta, because 7.0.0 wasn't finished yet. If you have one of them, choose **Stable** to move to the finished 7.0.0 (on `v2026.12.21`, do the fix below first).

On `v2026.12.27`, the Beta channel covers AlpacaBridge only: other OpenAstro programs, such as Ara Server, stay on finished versions. If you want to test their betas too, delete `/etc/apt/preferences.d/openastro-beta.pref` and keep the channel on Beta.

### Fix the update channel on v2026.12.21

The image from 2026-12-21 (`v2026.12.21`) has a mistake, no matter when you installed it: it follows the betas while AlpacaBridge says **Stable**, and choosing Stable changes nothing. To see if yours has it, log in (`ssh astro@openastro.local`) and run:

```bash
cat /etc/apt/sources.list.d/openastro.list
```

If the line ends in `main beta`, fix it with these two commands. You don't need to flash the SynLink again, and nothing is removed:

```bash
sudo sed -i 's/ trixie main beta$/ trixie main/' /etc/apt/sources.list.d/openastro.list
sudo apt update
```

The SynLink is now on Stable, and AlpacaBridge shows it correctly. If that's what you want, you're done.

To keep getting AlpacaBridge betas, first run this, so that only AlpacaBridge comes from the beta packages:

```bash
sudo tee /etc/apt/preferences.d/openastro-beta.pref > /dev/null << 'EOF'
# OpenAstro: take only AlpacaBridge from the beta packages, not Ara.
# Delete this file to get the Ara betas too while AlpacaBridge is set to Beta.
Package: *
Pin: release o=OpenAstro,c=beta
Pin-Priority: -1

Package: alpacabridge alpacabridge-dbgsym
Pin: release o=OpenAstro,c=beta
Pin-Priority: 500
EOF
```

Then set **Update channel** to **Beta** in AlpacaBridge.

---

## Using a VM

The scripts work from a Linux VM, as long as the VM can take over the SynLink's USB connection. The catch is that the SynLink **connects twice**:

1. when it enters Maskrom ("Fuzhou Rockchip", `2207:350a`), and
2. again about 10 seconds later, after the script sends it the loader, as a USB disk (`2207:0010`).

Each time, the VM software may hand the new device to the host computer instead of the VM. If that happens, the script waits and shows a reminder. Connect the device to the VM and the script picks it up again automatically.

**VMware Fusion / Workstation:** when the "connect to host or VM" prompt appears, choose the Linux VM. If no prompt appears, go to **Virtual Machine → USB & Bluetooth** (Fusion) or **VM → Removable Devices** (Workstation) and connect the Rockchip device. Do this both times.

**VirtualBox:** add a USB device filter for **Vendor ID `2207`** in the VM's USB settings. The VM then grabs the device automatically both times. USB 2.0/3.0 support needs the VirtualBox Extension Pack.

**UTM, Parallels and others:** the same idea applies. Connect the "Fuzhou Rockchip" USB device to the VM when it appears.

To check from inside the VM that the device arrived:

```bash
lsusb | grep 2207
# Bus 001 Device 020: ID 2207:350a Fuzhou Rockchip Electronics Company
```

On a Mac, the VM's USB controller needs to be USB 2.0 or 3.x (the VMware default).

---

## Restore the stock firmware

> Tested on a real SynLink (2026-12-20): AraOS → stock, both partitions verified, and the stock firmware booted normally afterwards.

```bash
sudo scripts/restore-stock
```

It takes the newest backup in `synlink-backup/` (or `--image FILE`), checks its sha256, that it holds the stock rootfs and the stock partition table, then puts the SynLink in USB disk mode and writes back the two partitions AraOS replaced, `boot` and `rootfs`, verifying each, with a percentage and the time left. When it says **FINISHED**, power-cycle the SynLink. With `--full` it writes the whole system region from the backup instead (for a unit whose other partitions were damaged). The `SYNLINK` partition with your images is never written.

**Settings and files saved inside AraOS are erased**, so copy anything you want to keep off the SynLink first.

```
sudo scripts/restore-stock [options]

  --image FILE       backup image to restore (default: newest in --backup-dir)
  --backup-dir DIR   where backups live (default: ./synlink-backup)
  --full             restore the whole system region, not just boot + rootfs
  --timeout SECS     how long to wait for the device each time (default 600)
  -y, --yes          don't ask for confirmation
```

---

## Troubleshooting

**The script waits forever and `lsusb` shows nothing from `2207`**
- Make sure you're using a data cable, plugged into the SynLink's **USB-C** port.
- The short has to be held while the SynLink powers on. A short applied after power-on does nothing; use the RESET pads.
- Make sure it's pads **1 and 2** (the left end, the `MASKROOM` side).
- On a VM, the device may have gone to the host. See [Using a VM](#using-a-vm).

**"still waiting for the SynLink USB disk (2207:0010)"**
This is the second connection. On a VM, connect the Rockchip device to the VM again. On a real Linux machine, try another USB port or cable.

**"not a stock-layout SynLink eMMC; nothing was written"**
The disk that appeared doesn't have the SynLink's partition table, so the script stops before touching it. Check that the right device is connected.

**"not enough space"**
Free some space or use `--output` to point at a disk with at least 63 GB free. With `--system-only`, which leaves out your photos and videos, 14 GB is enough.

**The progress line says "no data for ..."**
The SynLink has stopped answering for the moment. If the time keeps climbing for more than a minute or two, press Ctrl-C, check the cable (and on a VM, that the device is still connected to the VM) and run the script again.

**The read stops partway**
The script deletes the incomplete file. Re-run `sudo scripts/backup`. If the SynLink is still showing up as a USB disk, the script picks up from there. Otherwise, enter Maskrom again.

**A write fails or doesn't verify**
Nothing is lost: re-run the same script. U-Boot is never written by `install` or the default `restore-stock`, so the SynLink can always reach Maskrom and USB disk mode again.

---

## Credits

The SynLink is made by [UMa](https://www.umainf.com/) and sold by Sky-Watcher. This project is not affiliated with either. rk-flashtool is based on Rockchip's open-source `rkdeveloptool`.

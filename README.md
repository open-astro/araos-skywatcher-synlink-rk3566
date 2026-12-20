# AraOS for the Sky-Watcher SynLink

<img src="docs/araos-logo.png" alt="AraOS logo" width="240">

Support for the **Sky-Watcher SynLink Universal Astroimaging Controller** (SKU S30125, made by UMa) in AraOS.

> **Status:** the port is in progress. What works today is the **stock firmware backup** described below. Take this backup before you try anything else on the device: Sky-Watcher doesn't publish a firmware image you can download, so your own backup is the only way back to stock.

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

Every Rockchip chip has a built-in USB recovery mode called **Maskrom**. The SynLink board has two labeled test pads for it. Shorting them while the unit powers on puts it into Maskrom. A Linux computer then sends the chip a small loader over USB-C and copies the eMMC straight off the chip. This doesn't need a password, a network connection or the Sky-Watcher app.

The backup is **read-only**. Nothing on the SynLink is changed or erased.

`scripts/backup` does all of it on its own: it installs what it needs, downloads and builds [rk-flashtool](https://github.com/open-astro/araos-zwo-asiair-plus-rk3568), waits for the device, reads it, verifies the copy and reboots the SynLink. You only do two things by hand: short the pads, and on a VM, connect the USB device to the VM when it appears.

### What gets backed up

The eMMC is laid out like this. By default the backup covers everything the SynLink needs to boot, about **13.2 GB**, and skips the large user-data partition where your photos and videos are stored:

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
| `SYNLINK` | 49 GB | your images and videos (shows up as the USB drive) | only with `--full` |

Add `--full` to copy the whole 62.5 GB eMMC, including your images.

### What you need

- **A Linux computer or Linux VM** with a free USB port. The script uses `apt`, so Debian, Ubuntu, Raspberry Pi OS and similar work out of the box. A Linux VM on a Mac (VMware Fusion, Apple Silicon or Intel) is how this was developed and tested; see [Using a VM](#using-a-vm).
- **Disk space:** about **14 GB** free for the normal backup, about **63 GB** for `--full`. Use `--output` to write to a bigger or external disk.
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

![SynLink board: MASKROM and RESET pads](hardware/synlink-rk3566/maskrom-pads-metered.png)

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
==> Waiting for the SynLink in Maskrom mode
    OK device found in Maskrom
==> Loading the SPL loader
    OK loader sent - the device now restarts its USB connection
    OK device back, eMMC answering
==> Reading chip, eMMC and partition table
    ...
==> Reading 13G from the eMMC (about 6 min over USB 2.0)
```

On a VM, connect the device to the VM **both** times it appears. See [Using a VM](#using-a-vm).

The read runs at about 40 MB/s, so the normal backup takes about **5 to 6 minutes** and `--full` about 25 minutes.

### Step 5: Done

When it finishes, the script reboots the SynLink back into its normal firmware and prints where the backup is. By default it goes in `synlink-backup/` inside this folder:

```
synlink-backup/
├── synlink-rk3566-system-20261219-1600.img            the backup
├── synlink-rk3566-system-20261219-1600.img.sha256     its checksum
└── synlink-rk3566-system-20261219-1600.img.info.txt   chip, eMMC and partition details
```

Before it calls the backup done, the script checks that the image is exactly the right size and that it contains the same partition table as the device.

Close the case. The SynLink works exactly as before.

**Copy the three files somewhere safe off this machine**, such as an external drive or your main computer. If the VM's disk is ever lost, so is the backup. To check a copy later:

```bash
cd synlink-backup
sha256sum -c synlink-rk3566-system-*.img.sha256
```

### Options

```
sudo scripts/backup [options]

  -o, --output DIR   where to write the backup (default: ./synlink-backup)
  --full             back up the whole eMMC (~62.5 GB), including your images
  --no-reset         leave the SynLink in Maskrom when done
  --timeout SECS     how long to wait for the device each time (default 600)
```

To write straight to an external drive:

```bash
sudo scripts/backup --output /media/$USER/MyDrive/synlink-backup
```

---

## Using a VM

The backup works from a Linux VM, as long as the VM can take over the SynLink's USB connection. The catch is that the SynLink **connects twice**:

1. when it enters Maskrom, and
2. again a few seconds later, after the script sends it the loader. The chip restarts its USB connection at that point.

Each time, the VM software may hand the new device to the host computer instead of the VM. If that happens, the script waits and shows a reminder. Connect the device to the VM and the script picks it up again automatically.

**VMware Fusion / Workstation:** when the "connect to host or VM" prompt appears, choose the Linux VM. If no prompt appears, go to **Virtual Machine → USB & Bluetooth** (Fusion) or **VM → Removable Devices** (Workstation) and connect **Fuzhou Rockchip Electronics**. Do this both times.

**VirtualBox:** add a USB device filter for **Vendor ID `2207`** in the VM's USB settings. The VM then grabs the device automatically both times. USB 2.0/3.0 support needs the VirtualBox Extension Pack.

**UTM, Parallels and others:** the same idea applies. Connect the "Fuzhou Rockchip" USB device to the VM when it appears.

To check from inside the VM that the device arrived:

```bash
lsusb | grep 2207
# Bus 001 Device 020: ID 2207:350a Fuzhou Rockchip Electronics Company
```

On a Mac, the VM's USB controller needs to be USB 2.0 or 3.x (the VMware default).

---

## Restoring from the backup

> **Not yet tested on a SynLink.** The steps below are the standard Rockchip restore. Use them only if the SynLink no longer boots.

This writes your backup back over the start of the eMMC. Your images in the `SYNLINK` partition are left alone, because the normal backup doesn't include that area.

1. Check the backup first: `sha256sum -c synlink-rk3566-system-*.img.sha256`
2. Put the SynLink into Maskrom ([Step 4](#step-4-put-the-synlink-into-maskrom)).
3. From the folder that holds `rk-flashtool`: a checkout of [araos-zwo-asiair-plus-rk3568](https://github.com/open-astro/araos-zwo-asiair-plus-rk3568) next to this one, or `.tools/rk-flashtool` if the script downloaded it:

```bash
sudo ./rk-flashtool db blobs/rk356x_spl_loader_v1.23.114.bin
# on a VM: connect the device to the VM again here
sudo ./rk-flashtool wl 0 /path/to/synlink-rk3566-system-YYYYMMDD-HHMM.img
sudo ./rk-flashtool rd
```

---

## Troubleshooting

**The script waits forever and `lsusb` shows nothing from `2207`**
- Make sure you're using a data cable, plugged into the SynLink's **USB-C** port.
- The short has to be held while the SynLink powers on. A short applied after power-on does nothing; use the RESET pads.
- Make sure it's pads **1 and 2** (the left end, the `MASKROOM` side).
- On a VM, the device may have gone to the host. See [Using a VM](#using-a-vm).

**"still waiting for the device to reconnect after the loader"**
This is the second connection. On a VM, connect "Fuzhou Rockchip" to the VM again. On a real Linux machine, try another USB port or cable.

**"the device is in Loader mode"**
The SynLink started its stock bootloader instead of Maskrom, usually because the RECOVERY pads (3 and 4) were shorted. Power off and use pads 1 and 2.

**"not enough space"**
Free some space or use `--output` to point at a disk with at least 14 GB free (63 GB for `--full`).

**The read stops partway**
The script deletes the incomplete file. Re-run `sudo scripts/backup`. If the SynLink is still in Maskrom with the loader running, the script picks up from there. Otherwise, enter Maskrom again.

**"Read Flash Info failed" when using rk-flashtool by hand**
In Maskrom the chip can't read the eMMC until the loader has been sent with `db`. The script does this for you.

---

## Credits

The SynLink is made by [UMa](https://www.umainf.com/) and sold by Sky-Watcher. This project is not affiliated with either. rk-flashtool is based on Rockchip's open-source `rkdeveloptool`.

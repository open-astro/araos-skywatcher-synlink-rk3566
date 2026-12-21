# Sky-Watcher SynLink - Hardware Inventory

Status: **published specs + vendor manual only** (2026-12-19). Nothing below has
been captured from a running unit yet; fields marked _TBD_ need a live capture
(SSH, serial console or rockusb) the way the ASIAIR Plus and StellaVita
inventories were done.

The SynLink is an OEM product: the manual sends Windows-app downloads, warranty
and support to **UMa** (<https://www.umainf.com>), not Sky-Watcher.

## Overview

| Field | Value | Source |
|-------|-------|--------|
| Device | Sky-Watcher SynLink Universal Astroimaging Controller | Sky-Watcher USA |
| OEM | UMa (umainf.com) - app, firmware, support | Manual §2.3, §9.3 |
| Model / SKU | S30125 (UPC 810098971058) | Sky-Watcher USA |
| SoC | **Rockchip RK3566** | Manual §9.1, Sky-Watcher spec sheet |
| CPU | 4× Cortex-A55 (same core as the ASIAIR Plus RK3568) | SoC datasheet, not vendor-stated |
| RAM | 4 GB LPDDR4 | Manual §9.1 |
| Storage | 64 GB eMMC; external USB storage (exFAT, FAT32, ext4, NTFS) | Manual §9.1, §5.1 |
| microSD | None | Manual §1.3 (not in the port list) |
| WiFi | Dual-band 2.4 / 5 GHz (switchable in app), removable external antenna; AP and STA (join a router) modes | Manual §1.3, §8.2 |
| Bluetooth | Not in the manual. The Sky-Watcher feedback form has a "WiFi or Bluetooth Connection Issue" category, so the radio may have it | Feedback page |
| Ethernet / HDMI / GPIO header | None | Manual §1.3 |
| Boot time | ~30 s to "heartbeat" LED | Manual §2.4 |
| Price | $599 | Agena, Sky-Watcher USA |

## Ports (manual §1.3 numbering)

| # | Port | Qty | Notes |
|---|------|-----|-------|
| 1-2 | USB 2.0 Type-A | 2 | Ports 1, 2 and 7 share a **3 A** total budget |
| 3-6 | USB 3.0 Type-A | 4 | Shared **3 A** total budget. RK3566 has one USB 3 host lane - expect an internal USB 3 hub (_TBD_ chip) |
| 7 | USB 2.0 Type-C | 1 | "Connects to a host PC or low-speed USB devices" - **dual-role/OTG**. In stock firmware it shows up on a PC as a **read-only mass-storage drive** of the internal storage (§5.3). Almost certainly the RK3566 OTG port, i.e. the rockusb (Loader/Maskrom) port - _TBD_ |
| 8 | Serial port (RJ) | 1 | RJ12. Included cable goes to Sky-Watcher SynScan or Celestron AUX/HC ports. _TBD_ UART node and levels |
| 9 | 12 V power output | 4 | **Manual: 7 A per jack, 14 A total.** Retailers/Sky-Watcher USA say 5 A / 10 A. Switched? _TBD_ |
| 10 | 12 V power input | 2 | Wired **in parallel**. DC 5.5 × 2.1 mm, centre positive, 12 V @ 3-7 A per jack |
| 11-12 | Dew heater | 2 | Stepless PWM from the app; #11 is the one nearer the power input. _TBD_ PWM channels |
| 13 | Sensor port | 1 | "Reserved for future sensor expansion" - _TBD_ bus (I2C/UART?) |
| 14-15 | Mounting holes | 2 | Manual: 1/4" and 3/8". Retailers: M4 and 1/4"-20 |
| 16 | Power switch with LED | 1 | "Press to power on, release to power off" - latching switch, not a soft button |
| 17 | Status LEDs | 2 | Guiding LED + Sequence LED (see LEDs below) |
| 18 | WiFi antenna | 1 | Removable |

No reset, recovery or maskrom button is documented.

### LEDs (manual §9.1)

| LED | Pattern | Meaning |
|-----|---------|---------|
| Power (in switch) | Heartbeat | Running normally (probably the Linux `heartbeat` LED trigger) |
| | Solid on | System error or network-module failure |
| | Rapid flash ("timer mode") | Firmware update or factory reset in progress |
| Guiding | Heartbeat / rapid flash / off | Guiding / calibrating / inactive |
| Sequence | Heartbeat / rapid flash / off | Running / delay-countdown / inactive |

The power LED can be turned off during imaging in the app (Config > Operation).

## Physical

| Field | Value |
|-------|-------|
| Dimensions | 113 × 30 × 68.25 mm without antenna (retailer figure; the manual says "[TBD]". The published 6.68" is wrong: 68.25 mm = 2.69") |
| Weight | 255 g (9 oz) (manual says "[TBD]") |
| Mounting | Dovetail (finder-shoe) foot on the back or side holes |
| Operating temp | -10 °C to 40 °C |
| Made in | China |

## In the box

- SynLink controller
- Dovetail kit (foot + screws)
- WiFi antenna
- Sky-Watcher mount serial cable (RJ)
- DC cables. The manual lists 2× 0.3 m M-M, 0.5 m M-M, 1 m M-M and **1 m** M-F. Sky-Watcher USA lists **one** 0.3 m M-M and a **0.5 m** M-F
- Power supply **not** included

## Stock software

| Field | Value |
|-------|-------|
| Control app | SynLink (free) - iOS 12+, Android 7+ (Google Play), macOS 12.4+ (App Store), Windows 7+ (installer from umainf.com) |
| Default hotspot | SSID `SynLink_XXXX` (random code), password **`12341234`** |
| STA mode | Joins a home router or phone hotspot; optional 4-digit "pre-connection auth" code for LAN clients |
| Stock OS | **Ubuntu 22.04 (Jammy)** - from the SSH banner `OpenSSH 8.9p1 Ubuntu-3ubuntu0.13` (see Live capture) |
| Device stack | **INDIGO 2.0-387** server + agents, plus UMa's own `indigo_agent_unigo` for the SynLink hardware (see Live capture). Not INDI, and not PHD2 - the guiding is INDIGO's Guider Agent |
| Image formats | RAW, TIFF, XISF, FITS; video SER, AVI |
| Firmware version | Shown in app: Home > Others > System Status |

### Firmware delivery (from the UMa forum, 2026-12-19)

- Vendor forum: <https://discuss.umainf.com> (Flarum). UMa devs active there.
- **No standalone firmware image is published.** Firmware ships inside the app
  (App Store / UMa desktop app) and is pushed to the device over WiFi; the
  on-device update service is the JSON API on **:8081**
  (`{"version":"1.0.6","type":"stable"}`).
- Latest firmware is **1.0.8** (2026-12-18); this unit is on 1.0.6.
- **No SSH / root / default-credential info anywhere** (vendor, forum, Sky-Watcher).
- Pivot: for the port, the firmware **package** (and the eMMC backup) matter more
  than SSH. Capturing the update - the URL the desktop app fetches, or the file it
  caches before pushing to :8081 - would yield an image to extract offline (boot
  chain, kernel, DTB, rk3566 flash layout).

### UMa ecosystem (recon 2026-12-19)

- Desktop/mobile app: **`com.uma.unigo`** ("SynLink"), Flutter + a Rust core
  (`libuniviewer`, `unisolver_frb`) + Firebase (RemoteConfig, Crashlytics).
  Mac build is Mac App Store, sandboxed. App version 1.0.8. The on-device
  software is INDIGO + `indigo_agent_unigo`; "unigo" is UMa's internal name.
- Firmware is **not** published as a file: no standalone download, nothing in the
  app bundle, not on GitHub, no public Firebase bucket
  (`unigo-app-59188.firebasestorage.app` → 404). The app fetches it at runtime
  from the cloud API and pushes it to the device's :8081 service.
- Cloud API hosts (from the app's Dart snapshot): `api.umainf.com` (nginx),
  **`api-go.umainf.com`** (Go backend - the likely firmware/OTA service),
  plus `manuals.`, `tutorial.`, `discuss.umainf.com`. Exact firmware endpoint
  needs a live capture of the app's request; guessed paths all 404.
- **GitHub `UMa-Technology`** (8 public repos) - useful for the port:
  - `asi-camera-linux-investigation` - ZWO ASI cameras on Linux, exposure
    failures and video stalls (same usbfs ground as our other boards)
  - `unisolver` (Rust plate solver on tetra3rs) + `unisolver-data` (star DBs),
    `objects_algorithm` (AA+-based), `skymap` (Stellarium Web Engine fork),
    an `astrometry.net` fork
  - No firmware or board-support repo.

### Firmware update and recovery (manual §8.1, §8.2)

- **Update:** the app downloads a firmware package (Stable or Beta channel) to the phone or computer while it has internet, then pushes it to the controller over the SynLink WiFi (Config > SynLink > Firmware Update). None is published on Sky-Watcher's Firmware & Software page as of 2026-12-19. **The app has to download that package somewhere, so we may be able to get a stock firmware image from the macOS/Windows app's cache** (_TBD_).
- **Factory reset:** an empty `synlink.txt` in the root of a USB drive, inserted while the unit is off, then power on. It "flashes the factory firmware" in ~2 min. So the eMMC keeps a **factory image or recovery partition**, and the stock OS **scans USB drives at boot for trigger files**.
- **WiFi reset:** same method with `wifi.txt`; restores the default SSID and password.

### Confirmed supported devices

Manual §2.2 (broader than the Sky-Watcher web list):

| Type | Brands |
|------|--------|
| Astro cameras | Altair, Meade DSI, FLI, MallinCam, MI, OGMA, OmegonPro, Player One, QHY, ZWO, ToupTek (+ OEMs: Bresser, EHD, Levenhuk, MallinCam, QSI, Rising, StarShootG, SVBONY) |
| DSLR / mirrorless | Canon, Fujifilm, Nikon, Sony |
| Mounts | Sky-Watcher SynScan (RJ12) / Legacy (USB/HC), Celestron AUX (RJ12) / w/HC, ES/Losmandy w/PMCB, iOptron, RainBow, Takahashi, Vixen, ZWO, LX200-based (10Micron, Astro-Physics, Avalon, EmCan, EQMac, Losmandy Gemini, Meade, OnStep, PegasusAstro, TeenAstro) |
| Focusers | Astroasis, Baader Planetarium, Celestron, Deep Sky Dad, FLI, Lacerta, Lakeside, MoonLite, Optec (TCF-S, FocusLynx), PegasusAstro (FC1/2/3), QHY, Shoestring, ZWO |
| Filter wheels | Astroasis, Atik, FLI, Manual, MI, Optec, PegasusAstro, Player One, QHY, SX, Trutek, ZWO |
| Rotators | Optec, PegasusAstro, WandererAstro, ZWO |
| Flat panels | Artesky, Geoptik, Lacerta, Optec, PegasusAstro, WandererAstro |

Sky-Watcher's per-model web list: <https://www.skywatcherusa.com/pages/synlink-feedback>

## Live capture - network (2026-12-19)

Unit on the LAN through a USB Ethernet dongle (the SynLink has no Ethernet
port). Firmware **1.0.6 (stable)**.

| Field | Value |
|-------|-------|
| Hostname | `SYNLINK-XXXX` (DHCP-registered; the suffix matches the `SynLink_XXXX` hotspot code) |
| OS | Ubuntu 22.04 (OpenSSH 8.9p1 Ubuntu-3ubuntu0.13) |
| Firmware | 1.0.6, channel `stable` (from the :8081 update API and the Unigo Agent `SYSTEM_INFO`) |

### Open TCP ports (full scan)

| Port | Service | Notes |
|------|---------|-------|
| 22 | OpenSSH 8.9p1 (Ubuntu) | Auth methods `publickey,password`. Credentials unknown |
| 111 | rpcbind | NFS/RPC - not yet enumerated |
| 7624 | **INDIGO server** 2.0-387 | Unauthenticated XML protocol; the SynLink app's control channel |
| 8081 | HTTP JSON - **firmware update service** | `GET /` → `{"status":"idle","progress":0,"version":"1.0.6","type":"stable"}` |
| 8082 | HTTP JSON API | `GET /` → `{"code":404,"message":"API not found"}` |
| 8086 | HTTP JSON API (CORS `*`) | `GET /` → 404 JSON |
| 8087 | unknown | No reply to `GET /` |
| 8088 | lighttpd 1.4.63 | `GET /` → 403 |

Alpaca discovery is on UDP 32227 (the Alpaca Agent's setting).

### INDIGO drivers loaded (33)

Agents: imager, guider, mount, auxiliary, astrometry, config, scripting,
**alpaca** (INDIGO's ASCOM Alpaca bridge), **unigo** (UMa, v2.0.0.7).

Cameras: altair, atik, fli, mallin, dsi, mi, ogma, playerone, ptp (DSLRs), qhy2,
qsi, sbig, sx, svb, svb2, touptek, uvc, asi, plus imager/guider/DSLR simulators.
ZWO: mount_asi, focuser_asi (EAF), rotator_asi (CAA). Other mount, focuser and
wheel drivers (SynScan, Celestron, LX200...) are loaded when needed: the Alpaca
device map lists `Mount SynscanAPP` and a `Touptek FILTERWHEEL` that are not
loaded now.

### `indigo_agent_unigo` - SynLink hardware, as INDIGO properties

| Property | Meaning |
|----------|---------|
| `CPU_TEMP`, `AMB_TEMP` | SoC temp (30 °C); ambient reads -14, probably no sensor on port 13 |
| `INPUT_VOLTAGE` | 12.9 V - there is an ADC on the 12 V input |
| `SYSTEM_PWM` OUT_1/OUT_2 (0-100) | **The two dew heater PWM channels** |
| `OTG_STATUS` HOST/DEVICE | **USB-C role switch** - currently HOST. DEVICE = the read-only mass-storage export |
| `EDISK_STATUS`, `DISK.EJECT_EDISK`, `SAVE_PATH` IDISK/EDISK | Internal storage at `/mnt/idisk`, USB drives as "edisk" |
| `LED_CONTROL.POWER_OPON_SEQUENCER` | Power LED off while imaging |
| `AGENT_POWER.SHUTDOWN` | Software shutdown |
| `SYSTEM_LOCATION` / `SYSTEM_DATETIME` | Site and time pushed from the app (holds the owner's GPS position - don't publish dumps) |

There's **no property for switching the 4 DC outputs**, so they are probably
always on (no GPIO control).

## Live capture - USB-C (2026-12-19)

USB-C (#7) connected to a Linux host (a VMware arm64 VM on the Mac). In normal
operation the port comes up as a **USB composite gadget** (`idVendor 1d6b`,
`idProduct 0104`, "Multifunction Composite Gadget"), i.e. the stock OS runs a
Linux USB gadget. Through VMware only **one** function was forwarded:

- Mass storage: product "SYNLINK Storage", manuf "UMA", class 08/06/50
  (SCSI bulk-only), `usb-storage`. Presents `/dev/sda`, **45.9 GB exfat,
  hardware read-only**. Contents = the idisk capture tree only
  (`LIVE/`, `PREVIEW/`, `SEQUENCER/`, `VIDEO/`) - user data, ~160 MB used.
  **No firmware, no rootfs, no OTA package.**

Implications:
- The composite gadget very likely also has a **network (RNDIS/ECM)** and/or
  **serial (ACM) console** function, but VMware forwards only the storage, so
  they're invisible here. A serial-console gadget would be a real access path -
  worth checking on a **bare-metal** host or by watching what the USB-C presents
  to the Mac (ACM/RNDIS). _TBD_.
- ~~This VM cannot do rockusb/maskrom flashing.~~ **Wrong - corrected
  2026-12-19:** the maskrom read worked from the VMware VM. The device drops
  back to the host when it re-enumerates after `db`; connecting it to the VM
  again is enough. `scripts/backup` waits for that.
- No `2207:xxxx` ever appeared, so the unit was not in loader/maskrom - it was in
  normal runtime (gadget) mode.

## Board teardown (photo, 2026-12-19)

Top-side photo of the opened unit (`IMG_2290.jpg`).

| Item | Finding |
|------|---------|
| Board | silkscreen **`PNSK-2612`** |
| SoC | **Rockchip RK3566** (confirmed on the die marking, not just the spec sheet) |
| DRAM | **ESMT** LPDDR4 BGA beside the SoC (the 4 GB) |
| eMMC | not visible top-side - likely on the back of the PCB |
| SPI NOR flash | SOIC-8 flash inside a dashed functional block near the maskrom pads - so the boot chain may live on SPI, system on eMMC |
| WiFi/BT | **AmPAK AP6256** shielded module (date 2550) - dual-band 802.11ac **+ Bluetooth 5.0**. Confirms BT hardware is present |
| PMIC | **Rockchip RK809-5** (standard RK356x PMIC), top-right of SoC |
| USB3 hub | **Cypress** USB3 hub (QFN + 26.000 MHz YXC crystal) - feeds the 4x USB-A 3.0 ports |
| **Boot-mode test points** | A **row of 4 gold pads** with silkscreen **`MASKROOM`** (sic) at the left end and **`RECOVERY`** at the right end (▲ = pin 1, RECOVERY side), next to the SPI flash SOIC-8 |
| **RESET** | **Separate 2-pad `RESET` test point** by the SoC - short the two pads to reset |

### This is the clean way in

The board exposes **labeled MASKROM and RECOVERY test points** - we do NOT have to
guess/short an eMMC data line like the ASIAIR. Forcing maskrom from the labeled
pad gives rk-flashtool full, password-free read of the whole eMMC = the stock
image (boot chain + all partitions) = the real porting payload and the "restore
to stock" source.

**Maskrom procedure** (original plan; superseded by `scripts/backup` and the
README - works from a VM too, and the pads are now metered, see below):
1. Build rk-flashtool; install `99-rk-rockusb.rules`.
2. Power off. Connect USB-C (#7) to the host.
3. **Short the `MASKROM` pad to GND** (or bridge the two labeled maskrom pads)
   while applying power. Release after ~1 s.
4. `sudo ./rk-flashtool ld` should show `Vid=0x2207,Pid=0x350a/b ... Maskrom`.
5. Load our SPL: the shipped `blobs/rk356x_spl_loader_v1.23.114.bin` is the
   rk356x loader (covers RK3566). Then read the full eMMC - no stock-loader
   LBA cap (unlike Loader mode on the ASIAIR).
6. Save the image BEFORE any write. Confirm the SPI-vs-eMMC boot split from the
   dump's GPT and the SPI contents.

Still TBD which exact pad is "short-to-GND"; verify pin-1/GND with a meter
against the two labels before bridging.

## Porting notes

- **Flashing path:** USB-C (#7) is the likely OTG port. rk-flashtool already knows the
  RK356x rockusb ID `2207:350a` (`src/RKScan.cpp`, `99-rk-rockusb.rules`).
  How to get into Loader/Maskrom with no button is _TBD_. Possibly a recovery
  pad on the PCB, or `reboot loader` from a shell.
- **Factory image on the eMMC:** the `synlink.txt` reset means a stock image lives on
  the eMMC. A full eMMC backup before flashing is still required (same rule as
  the ASIAIR and StellaVita), but this may also make "restore to stock" easier.
- **USB power budget:** 3 A per port group. Worth noting for cooled-camera
  users, though cameras draw cooler power from the 12 V outputs.

## To capture from the unit

1. ~~Network scan~~ - done (see Live capture). **SSH is open; need credentials**
2. Plug USB-C into a PC with `OTG_STATUS` set to DEVICE: what enumerates (VID:PID, mass storage, ADB, RNDIS?)
3. `/proc/cpuinfo`, `/proc/device-tree/compatible`, `uname -a`, `/proc/config.gz`, `dmesg`
4. eMMC partition table (`sgdisk -p /dev/mmcblk0` or rockusb `ppt`). Rockchip GPT? A/B? Where is the factory image?
5. WiFi/BT chip (`lsmod`, `/sys/class/net/wlan0/device`), USB hub chip (`lsusb -t`)
6. GPIO/PWM for DC outputs, dew heaters and LEDs; UART for the RJ12 port; sensor-port bus
7. The boot-time USB trigger-file handler (`synlink.txt`, `wifi.txt`)
8. Firmware package format from the app's update download

## Sources

- SynLink User Manual (EN), Sky-Watcher / UMa, PDF dated 2026-05-14, 41 pp: <https://cdn.shopify.com/s/files/1/0080/7095/5123/files/SynLink_User_Manual_-_EN.pdf>
- Sky-Watcher USA product page + spec tab: <https://www.skywatcherusa.com/products/synlink-universal-astroimaging-controller>
- Sky-Watcher SynLink feedback / compatibility: <https://www.skywatcherusa.com/pages/synlink-feedback>
- Agena Astro: <https://agenaastro.com/sky-watcher-synlink-universal-astroimaging-controller-s30125.html>
- High Point Scientific: <https://www.highpointscientific.com/sky-watcher-synlink-universal-astroimaging-controller>

### Boot-mode pads — METERED (2026-12-19, continuity vs DC-input-barrel GND)

Ground reference: outer barrel of the 12 V DC input jack (centre positive, so
barrel = GND). USB-A shell did NOT read as GND on this board, so it was not used.

Row of 4 pads, left→right (MASKROOM label left, RECOVERY label right, ▲=pin1 on
RECOVERY side). Red = beeped (GND), plain = no beep (signal):

| Pad | Meter | Function |
|-----|-------|----------|
| 1 (leftmost, under MASKROOM) | beep | **GND** |
| 2 | no beep | **MASKROM signal** |
| 3 | beep | **GND** |
| 4 (rightmost, by RECOVERY)   | no beep | **RECOVERY signal** |

Separate 2-pad RESET point near SoC: top pad = GND (beep), bottom pad = RESET
signal (no beep).

=> Layout is **two 2-pad jumpers** (signal + adjacent GND each), not a 4-signal
header. To force maskrom: **bridge pads 1 + 2** (short MASKROM signal to its GND).
This is confirmed safe — pad 1 is true GND, not a power rail. RECOVERY (pads 3+4)
is the loader/recovery path (capped read) and is NOT used.
See `maskrom-pads.png` for the pads to short (the README photo) and
`maskrom-pads-metered.png` for the ground pads found with the meter (1, 3, top RESET).

### eMMC CAPTURED — factory image (2026-12-19) ✅

Maskrom forced by shorting **pads 1+2** (MASKROM signal → its GND), SPL
`rk356x_spl_loader_v1.23.114.bin` downloaded, full unrestricted access (NOT the
capped stock-loader path). Done from the **VM** (VMware USB passthrough; the
device had to be manually re-attached to the VM after the `db` re-enumeration).

- Chip: `38 36 35 33` = rk356x (RK3566)
- eMMC: Samsung, 122,142,720 sectors (62.54 GB), 512 B/sector
- Partition layout (GPT):
  | part | LBA start..end | size |
  |------|----------------|------|
  | (idbloader/SPL gap) | 64..16383 | ~8 MB |
  | uboot | 16384..24575 | 4.2 MB |
  | misc | 24576..32767 | 4.2 MB |
  | boot | 32768..163839 | 67.1 MB |
  | recovery | 163840..294911 | 67.1 MB |
  | backup | 294912..360447 | 33.6 MB |
  | rootfs | 360448..25526271 | 12,884.9 MB |
  | oem | 25526272..25788415 | 134.2 MB |
  | SYNLINK (exfat user data) | 25788416..122142655 | 49,333.4 MB |

**Backup taken:** LBA 0..25788415 (system region only; the 49 GB SYNLINK data
partition was empty — unit was factory-fresh — so it was skipped).
- File: `/home/dev/synlink-backup/synlink-rk3566-factory-system.img` (13,203,668,992 B)
- sha256: `66d646c848b13b45e359a1c46225415739a191bcd82a2585dbe8504f8f35b933`
- Device reset (`rk-flashtool rd`) back to normal boot afterwards.

Next: loop-mount rootfs (offset 360448*512 = 0x2B000000) to map the OS, kernel,
DTB, INDIGO/unigo agent, and the OTA + factory-reset (`synlink.txt`) logic.

## Factory backup is INCOMPLETE - loader read cap (found 2026-12-19)

The 2026-12-19 maskrom backup is only good for its **first 32 MiB**. Every read
at or past LBA `0x10000` came back as `0xCC` filler while `rl` reported success
(12,560 of 12,592 MiB are `0xCC`). The host zeroes its buffer before each read,
so the filler comes from the device: the loader's usbplug answers but doesn't
serve those sectors. Same symptom the ASIAIR Plus hit in Loader mode.

| Region | LBA | In the backup? |
|--------|-----|----------------|
| GPT + idbloader (DDR V1.13 + SPL) | 0..16383 | yes |
| uboot (FIT: U-Boot + ATF + OP-TEE) | 16384..24575 | yes |
| misc | 24576..32767 | yes |
| boot - first 16 MiB (FIT header + **DTB** + start of kernel) | 32768..65535 | yes |
| boot - rest of kernel + resource | 65536..163839 | **no** |
| recovery, backup, rootfs, oem | 163840..25788415 | **no** |

- The loader used (`rk356x_spl_loader_v1.23.114.bin`) already holds rkbin's
  newest public usbplug, **v1.17** (byte-identical), with the **RK3568** 1560 MHz
  DDR blob. A fresh rkbin loader would not change the reader.
- Next try: loaders with older rkbin usbplugs (v1.16, v1.14, v1.10, v1.05), probed
  one by one past LBA 65536 before any full read. `scripts/backup` now refuses to
  start unless the rootfs superblock reads as ext4, and refuses an image that has
  `0xCC` MiBs.
- Fallback: the vendor U-Boot console on UART2 (see below) - `ums`/`rockusb`
  from U-Boot, or the booted system.
- Maskrom took Rockchip's unsigned public loader, so **secure boot is not fused**:
  we can replace the whole boot chain. (The kernel FIT is signed with an RSA
  key named `dev`, but that's U-Boot's check, and it's U-Boot we replace.)

## Hardware map from the stock device tree (2026-12-19)

From the DTB inside the `boot` FIT (sha256 matches the FIT's signed hash).
Model string **`VUIOT DXZ V10 Board`**, compatible `rockchip,rk3566`, vendor
Rockchip BSP kernel (FIT: fdt + kernel 38 MB uncompressed + resource). Boot chain
is the Rockchip vendor stack: DDR V1.13, vendor U-Boot (next-dev, with rockusb
and fastboot), ATF, OP-TEE. bootargs `console=ttyFIQ0 root=PARTUUID=614e0000-0000`.

| Function | Hardware | Pins / node |
|----------|----------|-------------|
| Debug console | UART2 m0, **1,500,000 baud** (fiq-debugger, ttyFIQ0) | GPIO0_D0 / GPIO0_D1 - test pads _TBD_ |
| Other UART (unknown use) | UART9 m1 - `/dev/ttyS3` on AraOS (needs `8250.nr_uarts=10`) | GPIO4_C5 / GPIO4_C6 |
| **Mount serial (RJ12 #8)** - the stock `synscand` and Celestron tools are set to `cxn.serialname: ttyS0` | UART0 with RTS/CTS - `/dev/ttyS0` on stock and AraOS | GPIO0_C0/C1, RTS GPIO0_C4, CTS GPIO0_C7 |
| BT (AP6256) | UART1 m0 + RTS/CTS | GPIO2_B3/B4; reset GPIO2_B7, wake GPIO2_C1, host-wake GPIO2_C0 |
| WiFi (AP6256, `ap6256`) | SDMMC1 (SDIO, 4-bit, SDR104) | enable GPIO2_B1 (act-low pwrseq), host-wake GPIO2_B2 |
| Dew heaters #11/#12 + one spare | **PWM4, PWM6, PWM7** enabled, no kernel consumer (userspace sysfs PWM) | GPIO0_C3, GPIO0_C5, GPIO0_C6 |
| Sensor port #13 | custom pin group **`humidity-io`**, no kernel consumer - looks like a single-wire temp/humidity probe (DHT/AM2302-style) | **GPIO3_C0** |
| 12 V input voltage | SARADC (`rk3568-saradc`, vref LDO7); ch0 = recovery key | channel _TBD_ (live) |
| LEDs (gpio-leds) | led1 heartbeat (power), led2 timer, led3 on | GPIO3_B1, GPIO3_B2, GPIO3_B5 (all active-low) |
| USB hub power | `vcc-usb-hub` fixed regulator | enable GPIO0_A6 |
| USB 3 host (Cypress hub) | dwc3@fd000000 host + naneng combphy | - |
| USB-C #7 | dwc3@fcc00000 **OTG**, high-speed | - |
| Recovery key | adc-keys on SARADC ch0 | the RECOVERY pads |
| PMIC | RK809 @ i2c0 0x20; RK8603 CPU regulator @ 0x43 | - |
| eMMC | sdhci@fe310000 | - |
| microSD | SDMMC0 is **enabled** in the DT (with card-detect) though no slot is documented - possibly unpopulated pads | _TBD_ |
| Temps | tsadc (SoC + GPU) | `CPU_TEMP` in unigo |

Not in the DT: anything switching the four 12 V outputs. Unless the unigo agent
drives a raw GPIO, they are always on. The stock software is still catching up
with the hardware (the sensor port is "reserved for future expansion", the
third PWM is unused by the app), so our image can expose what's wired.

## Driver & runtime map - VERIFIED ON THE UNIT (2026-12-19)

Captured over SSH from the running stock unit (firmware 1.0.6, kernel **5.10.226**,
`PRETTY_NAME="SynLink Custom System"`, Ubuntu 22.04 userland). `/proc/cmdline`:
`...androidboot.mode=normal androidboot.verifiedbootstate=orange rw rootwait
earlycon=uart8250,mmio32,0xfe660000 console=ttyFIQ0 root=PARTUUID=614e0000-0000`.
`verifiedbootstate=orange` = unlocked; the board boots an unsigned kernel.

The stock hardware control is **userspace shell**, not a kernel driver: UMa's
`/home/unigo/apps_a/utility.sh` pokes sysfs. That file is the authoritative pin map;
copies of all the scripts are in `../../../SynLink/analysis/live/` (not committed).
So AraOS needs only the standard mainline drivers below + our own helpers; no vendor
kernel module is required for any of the astro I/O.

### eMMC partition map (live `mmcblk0`, matches the GPT)

| dev | size | role | mount |
|-----|------|------|-------|
| mmcblk0p1 | 4M | uboot (FIT: U-Boot+ATF+OP-TEE) | - |
| mmcblk0p2 | 4M | misc | - |
| mmcblk0p3 | 64M | boot (FIT: kernel+DTB+resource) | - |
| mmcblk0p4 | 64M | recovery | - |
| mmcblk0p5 | 32M | backup | - |
| mmcblk0p6 | 12G | **rootfs** ext4 `linuxroot` | `/` |
| mmcblk0p7 | 128M | **oem** ext4 (holds `/mnt/uma/factory.tar.gz`) | `/mnt/uma` |
| mmcblk0p8 | 45.9G | **SYNLINK** exfat (capture store = "idisk") | `/mnt/idisk` |

### Confirmed hardware mapping (resolves the DT TBDs)

| Function | How stock drives it | Confirmed detail |
|----------|--------------------|------------------|
| **Input voltage (12 V)** | SARADC IIO `in_voltage1_raw`, shared `in_voltage_scale` (=1.7578125 mV, i.e. 1.8 V / 1024) | `V = raw × scale/1000 × 16.0376`. Live: raw 455 → **12.8 V**. Divider ratio **16.0376**, 10-bit (ADC_MAX 1024) |
| **Ambient temperature** | SARADC `in_voltage2_raw` + NTC math | NTC 10 kΩ, **β=3950**, R25=10 kΩ: `Rntc = 10000·adc/(1024-adc)`. Live raw 895 → open/implausibly cold ⇒ **no NTC fitted on this unit** (matches `AMB_TEMP≈-14`) |
| **Dew heater PWM** | `pwmchip1` (=PWM6, fe6e0020) and `pwmchip0` (=PWM4, fe6e0000) | `PWM_PERIOD_NS = 2,000,000,000` ⇒ **0.5 Hz**, duty 0-100 %. Only **two** channels are driven; `pwmchip2`/PWM7 exists but the CLI rejects it ⇒ **spare heater channel** |
| **LEDs** | `/sys/class/leds/led1\|led2\|led3` triggers | **led1 = Power** (GPIO3_B1, heartbeat/on=error/off), **led2 = Guiding** (GPIO3_B2, timer/heartbeat), **led3 = Sequencer** (GPIO3_B5) |
| **SoC temp** | `thermal_zone0/temp` (tsadc) | /1000 °C |
| **Recovery key** | SARADC `in_voltage0` (adc-keys), idle raw ~1023 | the RECOVERY pads |
| WiFi | `brcmfmac` (built-in), SDIO on mmc1 | `wlan0`, AP mode hotspot is the default; chip AP6256 (BCM43456) |
| Bluetooth | `hci_uart`/`btbcm` **serdev**, built-in | `hci0` Bus: UART, up at boot - the mainline `brcm,bcm4345c5` serdev path works |
| USB-A 3.0 ×4 | **two Cypress hubs**: `04b4:6500` (USB3, 5 Gbps) + `04b4:6502 CY4609` (USB2 companion) | behind dwc3 host + combo PHY |
| USB-C #7 | **USB gadget** (`otg.sh`→configfs `g1`): `mass_storage.0` **ro + removable**, idVendor 0x1d6b / idProduct 0x0104 | modules `libcomposite usb_f_mass_storage usb_f_acm`; LUN file left empty, swapped to signal media-change |
| USB Ethernet | `ax88179_178a` (and present kernel has it) | tested with an AX88179 dongle = `eth0` |
| Kernel modules | 174 `.ko` present, but wifi/BT/PWM/SARADC are **built-in** (`modules.builtin`) | monolithic enough to boot headless with nothing loaded |

### "Factory reset" (`synlink.txt`) - it is NOT an image reflash

`unigo-restore.service` → `/home/unigo/.uma/restore.sh monitor` watches `/mnt/edisk`
(a USB stick) for **`synlink.txt`**; `wifi.txt` is handled by `wifi-reset.sh`. On
`synlink.txt` it extracts `/mnt/uma/factory.tar.gz` (or `factory-update.tar.gz` off
the stick) into `apps_a` and reinstalls `unigo.deb` + `astrometry.deb` - an
**application-level** restore, leaving the partition layout and rootfs OS intact.
So it is irrelevant to an AraOS flash (we replace p6 wholesale); we only need to not
be surprised by it.

### DC power outputs (4× 12 V jacks)

No GPIO/regulator for them in the DT and no switch in `utility.sh` or the INDIGO
`unigo` agent ⇒ **always on, not switchable** (confirmed: nothing toggles them).

### What still needs a meter (not knowable from software)

- **Input voltage + probe on AraOS 2026-12-20:** SARADC ch1 raw 453 -> 12.77 V with the stock formula (meter on a 100 % dew jack: 12.56 V, within ~2 %). Probe port 13 with the QHY 10k NTC: ch2 raw 550 -> 21.7 C with the stock formula (`R = 10000*adc/(1024-adc)`, beta 3950, R25 10k, as in the stock utility.sh); room thermostat 71-72 F. No probe reads 895. Spare PWM7 (`pwmchip2`) at 100 % puts nothing on either dew jack.
- **LEDs on AraOS 2026-12-20:** `synlink:power` = the light in the power switch (heartbeat trigger by default), `synlink:guiding` = the front status LED on the right (front of the case, power-switch text upright). `synlink:sequencer` is the other front LED (not seen: broken off this unit's board).
- ~~Which physical heater jack is which~~ **Metered on AraOS 2026-12-20:** port 11 (white, nearer the power input) = `pwmchip0` (PWM4), port 12 (black) = `pwmchip1` (PWM6). 100 % duty puts the supply voltage on the jack (12.56 V measured centre pin to ring), 0 % = 0 V. Polarity must be `normal` (the default after boot reads `inversed`), period 2 s like stock.
- RJ12 (#8): UART0 / `ttyS0` per the stock mount software's settings; confirm with a mount, plus signalling levels / half-duplex. What UART9 is wired to.
- Whether the spare PWM7 and the sensor-port GPIO3_C0 (`humidity-io`) are on a header/pads.

### CORRECTION 2026-12-19: sensor port #13 is ANALOG (SARADC ch2), not the digital pin

Confirmed on the unit: plugging a **10 kOhm NTC temperature probe** (3.5 mm TRS)
into port #13 drives **SARADC `in_voltage2_raw`** to a steady **511** at ~25 C -
mid-scale for a 10 k NTC with a 10 k top resistor - and UMa's
`utility.sh get-amb-temperature` reads **25.1 C**. So:

- **Port #13 = the ambient NTC temperature jack = SARADC channel 2** (what UMa calls
  "ambient"). It is the exact input described in the driver map above (`in_voltage2`,
  10 k / beta 3950 NTC math). A standard **10 k NTC thermistor probe works now, on
  stock**, and will work on AraOS with `ROCKCHIP_SARADC` + the same NTC formula - no
  special driver.
- **Known-good probe (verified on the unit):** the **QHY QFocuser** temperature
  probe reads correctly - steady raw 511 = 25.1 C, i.e. a 10 kOhm NTC at mid-scale.
  Use it or any plain 2-wire 10 kOhm NTC probe. Probes that did NOT work in testing:
  an Optec FocusLynx (TMP04 digital) probe, and two other 3.5 mm probes that read as
  open (raw ~890) - different thermistor value or TRS wiring.
- The digital **GPIO3_C0 (`humidity-io`)** line is a *separate* signal (a humidity
  data line), NOT the temperature jack. It stayed dead-static LOW through all probe
  tests, so it is unused/unpopulated here. The earlier "port #13 = GPIO3_C0" reading
  was wrong.
- The **Optec FocusLynx (TMP04)** probe still does not work: it is a digital
  duty-cycle sensor needing 4.5-7 V, not a 10 k NTC, so on the analog jack it just
  pulls ch2 around erratically (the 828-890 bounce) instead of reading. Use a plain
  **2-wire 10 k NTC thermistor probe** instead.

### Sensor port #13 - probed 2026-12-19 (GPIO3_C0 = gpio-112)

- Single digital data line, DT pin group **`humidity-io`** (GPIO3_C0), pull-none.
  **Stock kernel 5.10.226 has NO driver** for it: no `w1-gpio`, `w1_therm`,
  `wire`, `dht11` or `iio_hwmon` (neither module nor built-in), and nothing binds
  the pin. The manual's "reserved for future expansion" is literal - UMa wired the
  pin and shipped no software. So **no probe reads on stock, whatever its type**.
- The name `humidity-io` + a single 3.3 V-domain GPIO ⇒ the port is almost
  certainly intended for a **DHT-style single-wire humidity/temp sensor** (DHT22/
  AM2302) or possibly 1-Wire (DS18B20). AraOS `synlink.config` already enables
  `dht11` + `w1-gpio`/`w1_therm` for this pin.
- **Tested an Optec FocusLynx temperature probe** (optecinc.us/products/17560; the
  #19539 kit family) = Analog Devices **TMP04** digital sensor (duty-cycle square
  wave, open-collector, needs 4.5-7 V), **3.5 mm TRS** (3-contact) plug. Plugged
  into #13: GPIO3_C0 read a **dead static LOW** - 500,032 samples @ ~333 kHz, zero
  transitions. The probe is **not powered / not electrically matched** by this port
  (TMP04 wants 4.5-7 V; port is 3.3 V-domain and a different pinout), and its TMP04
  duty-cycle protocol is neither DHT nor 1-Wire. **Verdict: Optec TMP04 probe is the
  wrong sensor for this jack.**
- **Still need a meter** (nothing plugged): the connector type of #13 and whether
  any contact carries a supply rail (3.3 V? 5 V?) and its tip/ring/sleeve pinout.
  That decides which sensor (DHT22 vs DS18B20) to wire, and to which contacts.

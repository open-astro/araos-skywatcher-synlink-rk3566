# SynLink: AraOS mainline kernel

> **Status: released** (since `v2026.12.21`), with the AraOS Debian
> Trixie rootfs, and tested on hardware. The kernel's first boot test
> (2026-12-19) used the stock Ubuntu rootfs as a harness; see "Boot test" below.

## Kernel

The same pinned Armbian package as the ASIAIR Plus mainline image:
`linux-image-current-rockchip64` 26.8.1, **6.18.43-current-rockchip64**
(sha256 `cb29003f…3764`). No kernel rebuild: every driver the SynLink needs is
already in it, and everything needed to reach the root filesystem without an
initramfs is built in (`MMC_SDHCI_OF_DWCMSHC`, `EXT4_FS`, `SERIAL_8250_DW`,
`MFD_RK8XX_I2C`, `REGULATOR_RK808`, `REGULATOR_FAN53555`, `ROCKCHIP_IODOMAIN`).
WiFi (`brcmfmac`) is a module; Bluetooth (`BT_HCIUART_BCM`, serdev) is built in.

## Files

| File | What |
|------|------|
| `rk3566-synlink.dts` | The device tree source. Edit this one. |
| `rk3566-synlink-flat.dts` | Generated, self-contained copy (includes resolved) so the image build needs only `dtc`. |
| `flatten.sh` | Regenerates the flat copy from the source + linux-stable v6.18.43 DT files. Run it after every edit. |
| `../../../scripts/build/synlink-boot-image.sh` | Builds the p3 boot image. |
| `../../../scripts/build/mkbootimg-rockchip.py` | Android v0 + RSCE packer (same as the ASIAIR Plus build). |

## Build

```
hardware/synlink-rk3566/mainline/flatten.sh      # only after editing the .dts
scripts/build/synlink-boot-image.sh              # -> ../synlink-image/synlink-boot-6.18.43.img
sudo debootstrap --arch=arm64 --include=systemd,systemd-sysv,systemd-timesyncd,openssh-server,network-manager,dnsmasq-base,wpasupplicant,libpam-systemd,polkitd,wireless-regdb,iw,sudo,vim-tiny,less,locales,dbus,iproute2,iputils-ping,wget,curl,ca-certificates,usbutils,pciutils,kmod,bluez,avahi-daemon,libnss-mdns,exfatprogs trixie ../synlink-rootfs http://deb.debian.org/debian
sudo scripts/build/rootfs-setup.sh               # sets up ../synlink-rootfs
sudo scripts/build/rootfs-image.sh               # -> ../synlink-image/synlink-rootfs.img
scripts/build/release-assets.sh OUTDIR           # -> openastro-synlink-{boot,rootfs}.img.xz + .sha256
```

`rootfs-setup.sh` takes the WiFi and Bluetooth firmware from a stock backup
(`STOCK_SYSTEM_IMG`). Without one, copy `fw_bcm43456c5_ag.bin`,
`nvram_ap6256.txt` and `BCM4345C5.hcd` from `/usr/lib/firmware` of a released
AraOS image into a folder and set `AP6256_FIRMWARE_DIR` to it. Both ways are
checked against the same sha256.

It installs AlpacaBridge `7.0.0` from apt.openastro.net
(`ALPACABRIDGE_VERSION` changes it). `openastro.list` lists only `main`; the
`beta` component is added, for AlpacaBridge alone, only if the version is a beta.
`release-assets.sh` makes the files a GitHub release carries, under the
unversioned names `scripts/install` downloads, and checks each `.xz` unpacks
to the exact image.

The stock U-Boot's `bootcmd` tries `boot_android` before the signed `boot_fit`,
so the unsigned Android image in p3 (sector `0x8000`) wins. It reads the kernel
command line from the DTB's `/chosen/bootargs`:
`root=PARTUUID=614e0000-0000 rootfstype=ext4 rw rootwait console=ttyS2,1500000n8`.
The PARTUUID is the stock one for p6, so the stock partition table stays.

## Device tree map

Built from the stock DTB plus what was verified live on the unit (see
[`../inventory.md`](../inventory.md)). Pins taken from a reference board were
checked against the stock DTB.

| Hardware | Node |
|----------|------|
| CPU supply RK8603 @ i2c0 0x43 | `regulator@43`, `"rockchip,rk8603", "rockchip,rk8602"` (fan53555 driver) |
| PMIC RK809 @ i2c0 0x20, IRQ GPIO0_A3 | `pmic@20`, regulator tree as stock |
| IO domains | stock mapping: pmuio2 LDO6, vccio1 LDO4, vccio3 LDO5, vccio4 DCDC5, vccio5/6/7 SWITCH1 |
| eMMC | `&sdhci`, HS200 |
| WiFi AP6256 | `&sdmmc1` (SDR104, **capped at 100 MHz**) + `wifi@1`, pwrseq reset GPIO2_B1, host-wake GPIO2_B2, LPO `<&rk809 1>` |
| Bluetooth BCM4345C5 | `&uart1` (m0, xfer + CTS **+ RTS**), `max-speed` 1.5 Mbaud: shutdown GPIO2_B7, dev-wake C1, host-wake C0 |
| Input voltage + temp-probe jack | `&saradc` ch1 / ch2, vref `vcca_1v8` |
| Dew heaters | `&pwm4`, `&pwm6` (PWM7 spare, enabled) |
| LEDs | `gpio-leds`: `synlink:power` GPIO3_B1 (heartbeat), `synlink:guiding` B2, `synlink:sequencer` B5, active-low |
| RJ12 mount port (#8) | `&uart0` with RTS/CTS, `/dev/ttyS0` (the stock mount software uses ttyS0) |
| UART9 m1 | `&uart9`, purpose unknown; `/dev/ttyS3` (needs `8250.nr_uarts=10`) |
| Console | `&uart2` m0, 1,500,000 baud |
| USB-C (storage drive) | `&usb_host0_xhci` `dr_mode = "peripheral"`, high-speed |
| USB-A ports | `&usb_host1_xhci` + `&combphy1` -> Cypress hubs; hub enable GPIO0_A6. **All four USB2 PHY ports on** (`usb2phy0/1` host + otg) |
| SoC temperature | `&tsadc` |

Left out on purpose: HDMI/VOP/GPU, Ethernet, PCIe, audio codec, microSD (none
fitted or not used headless).

## Boot test (2026-12-19)

Flashed p3 only and kept the stock Ubuntu rootfs as a harness, with the 6.18
modules (`/usr/lib/modules/6.18.43-current-rockchip64`) and the stock AP6256
blobs under their mainline names (`/usr/lib/firmware/brcm/brcmfmac43456-sdio.{bin,txt}`,
`BCM4345C5.hcd`) added. Stock U-Boot took the unsigned Android image first, as
expected. Rollback: the stock p3 extracted from the UMS capture.

| Check | Result |
|-------|--------|
| Kernel, DT model | 6.18.43-current-rockchip64, "Sky-Watcher SynLink (RK3566)" |
| CPU | RK8603 detected, cpufreq 408 MHz - 1.8 GHz |
| eMMC | HS200, rootfs p6 by PARTUUID, no initramfs |
| Input voltage | SARADC ch1 raw 455 = **12.83 V** (same as stock) |
| Temp-probe jack | SARADC ch2 raw 895 (open, nothing plugged in) |
| SoC temperature | tsadc, 37-39 °C |
| Dew heaters | pwmchip0/1/2 (PWM4/6/7) |
| LEDs | `synlink:power` heartbeat, `synlink:guiding`, `synlink:sequencer` |
| USB-A | Cypress hub 04b4:6500 (5 Gb/s) + 04b4:6502, AX88179 USB Ethernet working |
| USB-C | UDC `fcc00000.usb`, configfs NCM gadget came up |
| WiFi | brcmfmac, firmware 7.45.96.27 (CLM built in; the clm_blob warning is harmless), scan sees 2.4 + 5 GHz. 5 GHz hotspot on channel 36 works **only with the stock nvram `ccode=DE`**: under `ccode=US` (rev 0) the firmware never beacons on 5 GHz and the hotspot is invisible. The user's country goes to the kernel regdom instead. With the country set to US in AlpacaBridge, an iPhone joined on channels 36 and 149 (2026-12-31). The hotspot starts on 2.4 GHz channel 6; the user switches to 5 GHz and sets the country in AlpacaBridge |
| WiFi hotspot + client | **One or the other, by decision.** Tested 2026-12-29 with a virtual `ap0` next to `wlan0`: hotspot on channel 6 with the client on channel 40 made the client drop repeatedly (0 of 50 pings); both on channel 40 was stable (300 of 300 pings), but the hotspot does not follow the client's channel by itself and changing it drops the client for about 15 s. So the image keeps the hotspot on `wlan0`, with no `ap0` |
| Bluetooth | hci_uart serdev, BCM4345C5 patched, BT 5.0, UP RUNNING |

Fixed along the way (first two boots): USB2 PHY host ports were disabled (hub
never enumerated, so no port power); 150 MHz SDIO gave CRC errors (-84) and
"dongle is not responding"; BT needed `uart1m0_rtsn` ("BCM: Reset failed (-110)").

Notes for the Debian rootfs:

- No `brcmfmac43456-sdio.clm_blob` yet: brcmfmac warns "limited channels". Find
  one for this firmware (7.45.96.27) or accept the default channel set.
- Stock `otg.sh` fails on 6.18 (`modprobe dwc3 dwc3-gadget` - built in now);
  AraOS needs its own USB-C storage gadget service anyway.
- `unigo-led.service` and the other stock services are UMa's; not carried over.

## Updating the kernel or device tree without maskrom

AraOS can rewrite its own `boot` partition (p3) while it runs, so a new boot
image doesn't need the case opened (tested 2026-12-20, the `8250.nr_uarts=10`
change):

```bash
scp synlink-boot-6.18.43.img astro@openastro.local:/tmp/
ssh astro@openastro.local
sudo dd if=/dev/disk/by-partlabel/boot of=/root/p3-before.img bs=4M   # rollback copy
sudo dd if=/tmp/synlink-boot-6.18.43.img of=/dev/disk/by-partlabel/boot bs=4M conv=fsync
sudo reboot
```

If the new image doesn't boot, maskrom + `scripts/install` (or writing the
rollback copy back to p3) recovers it.


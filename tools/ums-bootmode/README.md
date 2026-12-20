# UMS boot-mode loader

The SynLink's rockusb loaders (every rk356x usbplug, v1.05 to v1.17) stop
reading at 32 MiB and return `0xCC` filler past it while reporting success,
so a maskrom backup over rockusb is silently incomplete. The stock U-Boot
has a way round it: when the boot-mode register (PMU_GRF + 0x200,
`0xFDC20200`) holds `0x5242C30C` at boot, it runs `ums mmc 0` and shows the
whole eMMC to the host as a USB disk (`2207:0010`).

`ums.S` is a 17-instruction AArch64 stage that sets that register and does
the same second global soft reset as the usbplug (register writes copied
from `rk356x_usbplug_v1.17`). `mkloader471.py` puts it in place of the DDR
init stage (471) of Rockchip's `rk356x_spl_loader_v1.23.114.bin` (shipped
with rk-flashtool) and rebuilds the RKNS header and loader CRC. Send the
result to a device in maskrom with `rk-flashtool db`: the transfer reports
"failed" because the chip resets mid-transfer, then the stock U-Boot comes
up as a USB disk.

    python3 mkloader471.py rk356x_spl_loader_v1.23.114.bin ums.bin out.bin

Output sha256 `5ca5b797ea034c6bad600591c711bd79de0247825f2fd55f93b96851c0dcb29a`
(checked by `scripts/lib/synlink.sh`). `ums.bin` is `ums.S` assembled
(`aarch64-linux-gnu-as` + `objcopy -O binary`), sha256
`d8b6119cf81164e6b71cb6fdb039476ce4a7211289ac9cebb64b7514b2cab4e1`.

Used by `scripts/backup`, `scripts/install` and `scripts/restore-stock`.
Proven on hardware 2026-12-19/20 (full eMMC capture and AraOS flashing).

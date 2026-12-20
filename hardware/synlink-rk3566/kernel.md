# SynLink - what the AraOS kernel has to support

Source of truth: the stock device tree, pulled from the `boot` FIT on
2026-12-19 (sha256 matches the FIT's signed hash). Board model string
`VUIOT DXZ V10 Board`, `rockchip,rk3566`. Config options are in
[`synlink.config`](synlink.config), same format as the ASIAIR Plus `asiair.config`.

Stock kernel is **5.10.226** (Rockchip BSP), Ubuntu 22.04 userland, `verifiedbootstate=orange` (unlocked). The stock DTB is a Rockchip BSP tree
and won't boot a mainline kernel as is, so AraOS has its own mainline device tree:
[`mainline/rk3566-synlink.dts`](mainline/rk3566-synlink.dts) (on top of
`rk3566.dtsi`). See [`mainline/README.md`](mainline/README.md) for the build.

## Boot chain

- The stock vendor U-Boot (2017.09) can stay. Its control DT has **no signature
  key**, and secure boot is not fused in OTP (maskrom took Rockchip's unsigned
  loader). Its `bootcmd` is `boot_android ${devtype} ${devnum};boot_fit;bootrkp;...`,
  so an unsigned **Android v0 boot image** in p3 is tried *before* the signed
  stock FIT. AraOS uses that (same format as the ASIAIR Plus). **Confirmed on
  hardware 2026-12-19.**
- Stock bootargs: `console=ttyFIQ0 root=PARTUUID=614e0000-0000 rw rootwait`.
  Mainline has no FIQ debugger: use `console=ttyS2,1500000n8`.

## Hardware checklist

Status: **DT** = pins/node known from the stock DT. **TBD** = needs the full
eMMC capture (unigo agent) or a live probe.

| Hardware | Driver / config | Mainline DT node | Status |
|----------|-----------------|------------------|--------|
| PMIC RK809 (regulators, power-off, power key) | `MFD_RK8XX_I2C`, `REGULATOR_RK808`, `INPUT_RK805_PWRKEY` | `&i2c0 { pmic@20 }`, `system-power-controller` | DT |
| CPU supply RK8603 @ i2c0 0x43 | `REGULATOR_FAN53555` (rk860x) | `regulator@43 { compatible = "rockchip,rk8603" }` - check the kernel's fan53555 driver lists it | DT |
| RTC in the RK809 | `RTC_DRV_RK808` | comes with the PMIC | DT. **Is there a backup cell?** Matters for imaging time. TBD |
| eMMC (Samsung 64 GB) | `MMC_SDHCI_OF_DWCMSHC` | `&sdhci` | DT |
| WiFi AP6256 (BCM43456) on SDMMC1 | `BRCMFMAC` + `_SDIO`, `MMC_DW_ROCKCHIP`, `MMC_PWRSEQ_SIMPLE`, **`COMMON_CLK_RK808`** | `&sdmmc1`; pwrseq reset **GPIO2_B1** active-low, `clocks = <&rk809 1>` (32 kHz LPO); host-wake GPIO2_B2 | DT. Firmware `brcmfmac43456-sdio.*` + board `.txt` (nvram from stock rootfs, TBD) |
| Bluetooth AP6256 (BCM4345C5) on UART1 m0 + RTS/CTS | `BT_HCIUART_BCM`, `SERIAL_DEV_BUS` (**confirmed: stock hci0 is Bus UART via serdev, up at boot**) | `&uart1 { bluetooth { compatible = "brcm,bcm4345c5"; shutdown-gpios = GPIO2_B7; device-wakeup-gpios = GPIO2_C1; host-wakeup-gpios = GPIO2_C0 } }` | DT. `BCM4345C5.hcd` (same chip family as the ASIAIR Plus; `openastro-bt-attach` should carry over) |
| Debug console UART2 m0 @ 1,500,000 | `SERIAL_8250_DW` | `&uart2`, `stdout-path` | DT. Test pads TBD (photo of the board's underside) |
| **RJ12 mount port** - UART0 with RTS/CTS (GPIO0_C0/C1/C4/C7), `/dev/ttyS0` | `SERIAL_8250_DW` | `&uart0` | The stock synscand/Celestron tools use `ttyS0`. Levels and half-duplex (Celestron AUX) still to check with a mount |
| UART9 m1 (GPIO4_C5/C6), `/dev/ttyS3` on AraOS | `SERIAL_8250_DW` | `&uart9 { pinctrl-0 = <&uart9m1_xfer> }` | Purpose unknown. Registers only with `8250.nr_uarts=10` |
| USB-C #7 OTG: storage drive in device mode | `USB_DWC3_DUAL_ROLE`, `USB_CONFIGFS_*`, `USB_ROLE_SWITCH` | `&usb_host0_xhci { dr_mode = "otg" or "peripheral" }`, `&usb2phy0_otg` | DT. Stock switches host/device in software (`OTG_STATUS`); how is TBD |
| 4× USB3 via Cypress hub | `USB_DWC3`, `PHY_ROCKCHIP_NANENG_COMBO_PHY` | `&usb_host1_xhci`, `&combphy1` (verify which combphy) | DT |
| 2× USB2 ports | `USB_EHCI/OHCI_HCD_PLATFORM`, `PHY_ROCKCHIP_INNO_USB2` | `&usb_host0_ehci/ohci`, `&usb_host1_*`, `&usb2phy1` | DT. Which controller feeds which port TBD |
| USB hub power | regulator | `regulator-fixed`, enable **GPIO0_A6**, always-on | DT |
| **Dew heaters #11/#12** + a spare channel | `PWM_ROCKCHIP` (sysfs) | `&pwm4`=pwmchip0 (GPIO0_C3), `&pwm6`=pwmchip1 (GPIO0_C5), `&pwm7`=pwmchip2 (GPIO0_C6) | **Confirmed: PWM4+PWM6 are the 2 heaters @0.5 Hz (2 s period); PWM7 spare/unused.** Which jack=which chip needs a meter |
| **12 V input voltage** | `ROCKCHIP_SARADC` (IIO) | `&saradc`, vref LDO7 (scale 1.7578 mV) | **Confirmed: ch1**, `V=raw×scale/1000×16.0376` (ratio 16.0376). ch0=recovery key, ch2=ambient-NTC (β3950,10k; the external temp-probe jack #13; a 10k NTC probe reads 25.1C=raw511) |
| SoC / GPU temperature | `ROCKCHIP_THERMAL`, `NVMEM_ROCKCHIP_OTP` | `&tsadc` | DT |
| **Sensor port #13** | `DHT11` (also covers DHT22/AM2302) or `W1_MASTER_GPIO` | `humidity-sensor { compatible = "dht11"; gpios = <&gpio3 RK_PC0 ...> }` | Pin **GPIO3_C0** from the stock `humidity-io` group. **Protocol** TBD, and no probe to test with yet |
| LEDs | `LEDS_GPIO` + triggers | led1 **GPIO3_B1** = Power (heartbeat), led2 **GPIO3_B2** = Guiding, led3 **GPIO3_B5** = Sequencer - all active-low | **Confirmed live** (utility.sh) |
| Recovery key (RECOVERY pads) | `KEYBOARD_ADC` | `adc-keys` on SARADC ch0 | DT, optional |
| 4× 12 V DC outputs | none | none | No switch in the DT: probably always on. Confirm with the unigo agent |
| microSD | `MMC_DW_ROCKCHIP` | `&sdmmc0` | Enabled in the stock DT with card-detect, but no slot is documented. Probably unpopulated, so leave disabled |
| Ethernet | none on board | - | USB dongles only (`USB_RTL8152`, `AX88179` ...) |
| GPU, VPU, NPU, display, audio codec | not needed | leave disabled | Headless unit |

## Still needed to finish the DT and the hardware services

All TBD items come from one of two places:

1. **The full eMMC capture** (see inventory.md, "Factory backup is INCOMPLETE"):
   the unigo agent shows which ADC channel, which PWM per jack, the sensor
   protocol and the RJ12 UART. Also the WiFi nvram `.txt` and the BT `.hcd`.
2. **A live probe on our kernel**: read every SARADC channel at a known input
   voltage, toggle each PWM with a meter on the jacks, loop back the RJ12 UART.

# Hardware reference

Vsmart Active 1 (PQ6001, `zangyapro`): Qualcomm **SDM660**, PMIC **PM660 + PM660L**, eMMC, A/B
slots. A rebrand of the BQ Aquaris X2 Pro and close to the Xiaomi Mi A2 (`jasmine`), whose
device tree was the starting point.

## Hardware blocks

"Works" means tested on this phone, on a 7.2 kernel unless noted.

| Block | State | Details |
|---|---|---|
| CPU | works, no frequency scaling | 8 cores; the clocks stay as the bootloader set them. CPUs 0 and 5-7 are Kryo 260 Silver (part `0x801`, capacity 640), CPUs 1-4 Gold (`0x800`, 1024); about as fast as each other at these clocks |
| Idle power states | works | about 40 °C at idle. Each core: WFI, then two sleep states; the deepest, `cpu-sleep-<cluster>-1`, is power collapse of that core (about 92 % of the time when idle). The shared L2 caches never sleep: the device tree has no state for it |
| RAM | works | 3.67 GB usable of 4 GB |
| eMMC | works | HS400, 58.2 GiB, `mmcblk1`, controller `c0c4000.mmc` |
| USB device | works | NCM network gadget, phone `172.16.42.1` |
| USB OTG (host) | never tested | |
| SD card | never tested | enabled in the device tree |
| Panel | works | DJN HX83112A, 1080x2160, `card0-DSI-1`, compatible `djn,a1-hx83112a`; reset gpio53, vddio L11A, LAB/IBB 5.4 V, backlight `pm660l_wled` (0 to 4095) |
| Touch | works with `TOUCH=1` | Himax HX83112A, i2c-0 at `0x48`, irq gpio67, reset gpio66, product id `0x83112a` |
| GPU | works | Adreno 512 (freedreno FD512) |
| Video decode | H.264 works | Venus; other formats not tried |
| Video encode | does not work | see [`kernel/patches/`](../kernel/patches/README.md) |
| Wi-Fi, Bluetooth | work | WCN3990 (ath10k, snoc) |
| Charger, fuel gauge | work | `pm660-charger`, `qcom-battery` (PMI8998 fuel gauge driver); battery 3000 mAh, 4.40 V |
| Second charger | works | SMB1350/1351 at i2c `0x1d`, [notes](smb1351/README.md) |
| Audio | does not work | the speaker path (WSA881x on SoundWire) has no mainline support |
| Modem | never tested | |
| Accelerometer | works | `qcom-smgr-accel` through the sensor hub, buffer only, about 200 Hz; the [panel](panel.md#which-way-up) turns by it. Gyro, magnetometer and proximity are listed next to it, not tried |
| Camera, GPS, NFC, other sensors, vibration, fingerprint | not worked on | |

Firmware files and where they come from: [`vendor-blobs/`](../vendor-blobs/README.md).

## Buttons and USB IDs

- **Fastboot:** hold Volume Down + Power.
- USB ID `18d1:d001` when Linux runs (network), `18d1:d00d` in fastboot.

## Partitions

- `boot_a`, `boot_b`: pmOS boot image (current slot; the other one holds a copy, see
  [A/B slots](flashing.md#ab-slots-and-rescue)).
- `userdata` (about 53 GB): the pmOS root image, with its own `/boot` and `/` partitions inside.
- `modemst1`, `modemst2`, `fsg`, `fsc`: modem data with the IMEI. `persist`: factory data.
- `system_a/b`, `vendor_a/b`, `vbmeta_a/b`: left as stock. The modem, DSP and vendor partitions
  are read for firmware. There is no `dtbo` partition.

## Stock device tree

The stock boot image carries 111 device trees. The one named "BQ Zangya" is for the SDM636
variant. This phone is SDM660 (SoC id 317), and its board is **dtb51**, "SDM 660 PM660 + PM660L
MTP" (msm-id `0x13d`, board-id 8). Its CPU and voltage data differ from the SDM636 one; the
panel and second charger parts are the same.

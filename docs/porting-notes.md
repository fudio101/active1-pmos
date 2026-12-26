# Porting notes

What was learned while bringing the phone up. The current state of each block is in
[`hardware.md`](hardware.md).

## What is upstream

| Where | What |
|---|---|
| sdm660-mainline [#186](https://github.com/sdm660-mainline/linux/pull/186) | panel variant and the board's device tree |
| sdm660-mainline [#241](https://github.com/sdm660-mainline/linux/pull/241) | touchscreen driver support and DT, SMB1351 driver (v2) and DT |
| pmaports [!9720](https://gitlab.postmarketos.org/postmarketOS/pmaports/-/merge_requests/9720) | `device-vsmart-zangyapro`, `firmware-vsmart-zangyapro`, the panel kernel option |

Both kernel changes are in Nura's 7.2.15 kernel. Only the touch option is off there. What is
not merged is in [`kernel/patches/`](../kernel/patches/README.md) (not applied) and
[`kernel/fixes/`](../kernel/fixes) (applied with `TOUCH=1`).

## Why pmOS boots and Android GSIs do not

The Vsmart bootloader enforces dm-android-verity and adds this to the kernel command line:

```
root=/dev/dm-0 dm="system none ro,0 1 android-verity /dev/mmcblk0p15" skip_initramfs androidboot.veritymode=enforcing
```

A mainline kernel does not know these (`Unknown kernel command line parameters ... will be
passed to user space`). It starts its own initramfs and mounts the pmOS root without touching
android-verity. No lk2nd is needed.

## Panel

Mainline had `panel-himax-hx83112a.c` for another 1080x2340 DJN panel. It now has a second
variant, `djn,a1-hx83112a`: 1080x2160 at 60 Hz, 4 lanes, RGB888 burst mode (H fp40/bp12/pw4,
V fp32/bp2/pw2).

**The init is minimal on purpose.** The bootloader has already programmed the panel IC, and its
supplies stay on. So the driver only leaves sleep and turns the display on, and it **does not
pulse reset** (`soft_reset = false`): a reset would wipe the bootloader's setup and blank the
panel. The module is in the initramfs next to `msm`, so the screen lights early in the boot.

## Touch

The touch half of the HX83112A is a separate I2C device, handled by `himax_hx83112b`. The chip
starts in a safe mode, so the driver has an init step: clear the firmware ISR register
(`0x9000005c`), reset again, and write `0xa55aa55a` to `0x1000748c` to start the touch
algorithm. An early "Unknown product id: 83112a" was most likely a stale module.

Tested: interrupts and input frames match 1:1, full coverage (X 3-1079, Y 1-2159), up to 5
fingers. Touch works again after the panel was blanked and woken. The kernel logs one harmless
`Failed to read input event: -5` when the panel blanks.

If you capture events by hand over SSH, use `systemd-run`: a background `cat` under `sudo` dies
when the session closes, which looks like "no events". `./dev.sh touch-test` does this job.

## GPU

The zap shader `a512_zap.mbn` is what was missing. With it, freedreno reports FD512 (GLES 3.1),
`glmark2-es2-drm` scores about 512, and surfaceless and device EGL work too, so the GPU is
usable without a screen.

## Boot errors that are fixed

Both were harmless. Fixed on 2026-12-26 ([#9](https://github.com/fudio101/active1-pmos/issues/9)).

- **`a530_pm4.fw` failed with error -2, then -40.** The initramfs had the `msm` driver but not the
  GPU firmware, so the first load found nothing (-2). The -40 was not a symlink loop: `/lib` is a
  symlink, each firmware path tried costs one link, and the kernel stops after 40 links when the
  load runs inside a program's `open()`. `vsmart-zangyapro-gpu-initramfs` puts the three GPU
  files into the initramfs. The GPU now starts there, at about 9 s.
- **`cleanup_irq apid=52 sid=0x3 per=0xd8` with `bad_chained_irq`.** An over-voltage interrupt of
  the backlight (PM660L WLED) was already pending when Linux switched that block on, before the
  driver had claimed it. The fuel gauge (`per=0x40`) did the same on most boots. Fixed by
  [`kernel/fixes/spmi-pmic-arb-clear-stale-irqs.patch`](../kernel/fixes/spmi-pmic-arb-clear-stale-irqs.patch),
  so only with `TOUCH=1`. Nura's own kernel still prints it.

## Wi-Fi

linux-firmware's `board-2.bin` for WCN3990 ended in modem watchdog crashes on this phone
(seen June 2026, not tested again). The one that works is described in
[`vendor-blobs/`](../vendor-blobs/README.md).

## Charging and power

- The charger detects the port type: a computer port is SDP, about 450 mA; a wall charger is
  DCP, 1.5 A. The running phone needs about 0.5 A, so on a computer port **the battery drains
  while it says "Charging"**. Always use a charger of 2 A or more.
- Idle draw is about 2.4 W, heavy load 4-5 W. On a worn battery: about 4.5 h from 100 %.
- Temperatures while charging under load stayed below 60 °C.
- The charger driver's defaults (1.5 A, 4.4 V from `voltage-max-design`) are right, so the
  battery node needs no extra limits.
- The battery percentage comes from the fuel gauge hardware, not from a device tree table, so
  `ocv-capacity-table` has no effect. After a flat battery the value jumps until one full
  charge.
- With no daemon to watch it, a phone on battery ran until the PMIC cut it off at about 2.6 V.
  The gauge read 0 % 10-30 minutes before that. This is why the Server profile powers off
  at 5 %.

## Reboot hangs were a low battery

Soft reboots used to hang at a black screen. That happened only while the battery drained on a
weak charger. On a full battery and a 2 A charger, `reboot` and `poweroff` work. Changing the
PMIC's PS_HOLD reset type and restart priority did not help, and was reverted. If a hang comes
back on a charged phone: remove `quiet splash`, add `ignore_loglevel`, and read the panel.

## Boot slots

The first port did not mark a boot as successful. The bootloader counted down the slot's retry
number on each boot until the slot was unbootable and the phone stopped in fastboot. The device
package now depends on `qbootctl`, whose service marks each boot. More in
[A/B slots](flashing.md#ab-slots-and-rescue).

## Login prompts piling up on the panel

util-linux 2.42's `agetty` prints a new `login:` on every IP address event. On musl it reads
`/etc/issue` wrongly, gets an empty text and treats that as "changed"
([util-linux #4505](https://github.com/util-linux/util-linux/issues/4505)). This is why the
Server profile masks `getty@tty1`.

## Building a kernel from a source tree

`pmbootstrap build --src` copies the tree with `rsync --exclude-from=.gitignore`, which does not
understand `!` lines. On 7.2 that drops `kernel/time/timeconst.bc` and the build fails with
`No rule to make target 'kernel/time/timeconst.bc'`. Remove the `*.bc` line from the tree's
`.gitignore` for the build. (`./dev.sh build` does not use `--src`.)

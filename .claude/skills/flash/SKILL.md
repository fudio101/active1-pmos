---
name: flash
description: Flash the Vsmart Active 1 (vsmart-zangyapro) by cable - full image over fastboot, backup before and restore after, and rescue of a phone that does not boot. Erases the phone.
---

# Flash or rescue the Active 1

`DEV` below is `bash ${CLAUDE_SKILL_DIR}/../../../dev.sh`. Flashing erases `/home` of **everybody** on the phone. A kernel or package update does not need
it: use the `build` skill. Needs a person beside the phone, a USB cable (through a USB 2 hub if `fastboot` stalls), and a charger of 2 A or more.

## Flash

1. **Agree.** The user confirms that the other people on this phone know about it. `DEV lock take "flash"`.
2. **Image.** `DEV install`, then `DEV export`. Read its output: kernel version, touch module yes or no, `IMAGE_USER`.
   That user must be the name in `DEV ssh "getent passwd 10000"`: with another one, the restore refuses and the phone stays empty.
   The display mode in the output must be the one on the phone (`vsmart-zangyapro-<mode>` in `DEV status`): a restore keeps the image's.
3. **Backup.** `DEV backup`, while the phone still runs: in fastboot there is no SSH. Read the `!!` lines to the user; each one is something
   that will not come back. Done when all of them are accepted or fixed.
4. `DEV reboot fastboot`. `DEV flash` checks for exactly one phone and shows what it would write. With the user's OK: `DEV flash --yes`.
5. When it has booted: `DEV restore` (USB). Read its `!!` lines.
6. `DEV status`, every container in the list from step 3, and a login by each account. Then `DEV lock release`.

## Rescue

The phone does not boot, or hangs: hold Volume Down + Power for fastboot, connect the cable.

On WSL2 the program is `fastboot.exe`, and it reads only Windows paths: copy files to `FLASH_STAGE` and pass `$(wslpath -w <file>)`.

1. **Other slot.** `fastboot getvar current-slot`, then `fastboot set_active <the other one>` and `fastboot reboot`. That slot holds the last accepted kernel. Expect SSH
   over USB only (`172.16.42.1`), because its WiFi modules may be gone: put `ACTIVE1_PHONE=<user>@172.16.42.1` before `DEV` commands.
2. **Put the old kernel back**: on the phone, `apk add --allow-untrusted <file>` from `/var/lib/active1-apks/`, or
   `private/rescue/` in the checkout. Reboot, check `DEV status`.
3. **Boot image only**: `fastboot flash boot private/rescue/boot.img`. It fits only the installation it was copied from.
4. Nothing works: flash a full image as above and restore the newest backup.

Details and speeds: `docs/flashing.md`.

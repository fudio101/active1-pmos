---
name: build
description: Change and build the Vsmart Active 1's own system (vsmart-zangyapro) - touch kernel, kernel options and patches, the homeserver or a kiosk display package, update to a newer Nura kernel - and install the result on the running phone over SSH.
---

# Build for the Active 1 and install over SSH

`DEV` below is `bash ${CLAUDE_SKILL_DIR}/../../../dev.sh`; `DEV help` lists the commands. Needs the `setup` skill done, build machine included.
Installing over SSH keeps everything on the phone, so it is the normal way. Flashing (`flash` skill) is for a new install.

## Where things live

- `packages/<name>/`: our packages. A panel UI is its own package: read `docs/kiosk.md` before starting one.
- `kernel/touch.config`: options added to Nura's kernel when `TOUCH=1`. `kernel/patches/`: not applied, waiting for upstream.
- `pins`: the tested pmaports and pmbootstrap commits. `dev.sh` owns the build folder and throws away edits made there.
- Policy goes into a package, hardware fixes into the kernel. A change made by hand on the phone is lost at the next flash.

## A package

1. Edit it, raise `pkgrel`, `DEV checksum <name>`.
2. `DEV pkg <name>` → `build-output/*.apk`.
3. `DEV deploy <all new apks of that package>`: a dry run. Expect only the packages you built, plus nothing removed.
   A package with files under `/usr/lib/udev` or `/usr/share/mkinitfs` (old or new version) also rewrites the boot slot, which the dry run
   does not say. Tell the user, and treat it like a kernel: somebody with a cable at the next boot.
4. Show the user the dry run. With their OK, `DEV deploy --yes ...`, then `DEV status`, then `DEV lock release`.

Switching the display package: `DEV deploy --del vsmart-zangyapro-<old mode> <new apk>`. New dependencies are installed before that, with a normal
`apk add` on the phone (`DEV root 'apk add ...'`, with the user's OK), because `deploy` never downloads.

## The kernel

1. `TOUCH=1` in the config, then `DEV build` in the background (10 minutes to an hour).
2. **Somebody must be beside the phone with a cable for the first boot.** A kernel that hangs does not fall back to the other slot by itself.
   Ask the user to confirm this, and `DEV backup`.
3. `DEV deploy <kernel apk>`, show it, then with `--yes`. This pins the kernel, saves the old one in `/var/lib/active1-apks/` on the phone
   (it stops if it cannot), and pauses the boot-slot copy, so the other slot keeps the old boot image. Copy both the old apk and `/boot/boot.img` to `private/rescue/`.
4. `DEV reboot`. Then check: `DEV status`, `DEV touch-test` with a finger on the screen, WiFi, containers, and a second reboot.
5. All good: `DEV kernel-ok`, `DEV lock release`. It does not boot: "Rescue" in the `flash` skill.

## Newer Nura kernel

Nura ships a new `linux-postmarketos-qcom-sdm660`: set both commits in `pins` to current `main` commits, `DEV setup`, then build
package, kernel and image once before committing `pins`. Drop patches from `kernel/build-fixes/` that the new kernel already has. Then the kernel steps.

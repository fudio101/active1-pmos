# Windows 11 with WSL2

> **Untested.** Nothing here has been run on Windows with the current scripts. The image was
> built under WSL2 once, in June 2026, with older scripts. Treat every step as a first try.

The idea: everything runs inside WSL2, and Windows only provides `fastboot.exe` and the USB
devices.

## What you need

- **Windows 11.** The phone's USB network is NCM, which Windows 10 does not support out of
  the box.
- **WSL 2.5.7 or newer** with **Ubuntu 24.04** (`wsl --update`, then
  `wsl --install -d Ubuntu-24.04`).
- **Claude Code inside WSL2**, if you use it. Native Windows and Git Bash are not supported.
- pmbootstrap on WSL2 is not officially supported by its authors. If WSL does not work for
  you, a full Ubuntu virtual machine follows the [Linux setup](setup.md#linux) instead
  (USB in such a machine is also untested).

## Setup

In the WSL Ubuntu shell:

```sh
sudo apt-get update
sudo apt-get install git kpartx python3 openssl openssh-client sshpass
git clone https://github.com/fudio101/active1-pmos.git ~/active1-pmos
```

Keep the checkout on the WSL disk (under `~`), **not** under `/mnt/c`: file modes and speed are
wrong there.

`sudo` in WSL asks for a password, and Claude Code has no terminal to type it. Either run the
build commands yourself, or allow `sudo` without a password in this distro.

Then follow [`setup.md`](setup.md) from "The config file".

## On the Windows side

- **fastboot.exe:** install Google's
  [platform-tools](https://developer.android.com/tools/releases/platform-tools) and put the
  folder on `PATH`, or set `FASTBOOT` in your config to the `/mnt/c/...` path of
  `fastboot.exe`.
- **Do not install the Google USB driver package.** It claims the running phone's USB ID
  (`18D1:D001`) as an Android device, and then no network adapter appears.
- **Fastboot driver:** in fastboot the phone is `18D1:D00D`. If `fastboot.exe devices` shows
  nothing, bind the WinUSB driver to that device (Device Manager, or a tool such as Zadig).
- **USB network:** Windows should show a new network adapter, and `ssh` from WSL should reach
  `172.16.42.1`. If it does not, try
  [mirrored networking](https://learn.microsoft.com/windows/wsl/networking). `usbipd` should
  not be needed.
- **Tailscale** (or another VPN): install it on Windows only, not also inside WSL.

## Config lines for WSL

```sh
FASTBOOT=""                          # finds fastboot.exe on PATH
FASTBOOT_FLAGS="-S 20M"              # smaller pieces, if a large flash stalls
FLASH_STAGE="/mnt/c/active1-flash"   # required: fastboot.exe cannot read WSL paths
```

`./dev.sh flash` copies the images to `FLASH_STAGE` and passes Windows paths.

## Known build problems (seen in June 2026)

**`umount ... target is busy`** between pmbootstrap runs. On WSL2, `dev.sh` detaches the mounts that
are left over before each pmbootstrap command. If you run pmbootstrap by hand, do it yourself:

```sh
grep " $HOME/active1-build/work/" /proc/mounts | awk '{print $2}' | sort -r | xargs -r sudo umount -l
```

(Change `active1-build` if you set `BUILD_DIR`.)

**`./dev.sh install` ends with exit code 125** (the arm64 emulator registration was lost).
Shut pmbootstrap down and run the install again:

```sh
cd ~/active1-build/pmbootstrap &&
	./pmbootstrap.py -c ~/active1-build/pmbootstrap.cfg shutdown
```

## First try, in this order

None of these steps erases anything.

1. `./dev.sh setup`, `./dev.sh install`, `./dev.sh export`
2. `./dev.sh ssh uname -a` over USB
3. `./dev.sh backup`
4. `./dev.sh reboot fastboot`, then `fastboot.exe devices`, then `./dev.sh flash` (without `--yes`
   it only shows), then `fastboot.exe reboot`
5. `./dev.sh status`, `./dev.sh lock release`

A real flash erases the phone for everybody on it. Agree on it first, then follow
[`flashing.md`](flashing.md) from the backup to the restore.

---

Found a problem? Fix the skill or this page, so the next person does not hit it.

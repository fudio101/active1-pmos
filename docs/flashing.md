# Flashing and updating

Flash as rarely as you can. A flash erases the phone, and the bootloader's fastboot is picky
about USB ports. Packages, the kernel included, can be installed on the running phone.

## Update without flashing

- **Distro packages:** `sudo apk upgrade` on the phone. Read the
  [apk rules](cheatsheet.md#packages) first.
- **Your own packages:** build them, then deploy. `deploy` without `--yes` only shows what
  would happen. It refuses to remove packages or (without `--allow-downgrade`) to downgrade.

  ```sh
  ./dev.sh pkg vsmart-zangyapro-homeserver
  ./dev.sh deploy build-output/vsmart-zangyapro-homeserver-<version>.apk
  ./dev.sh deploy --yes build-output/vsmart-zangyapro-homeserver-<version>.apk
  ```

  The profile needs a display package. If the phone has none yet, build
  `vsmart-zangyapro-headless` too and pass both apks in one `deploy`.

Installing a kernel package on the phone writes the boot partition of the current slot by
itself (`deviceinfo_flash_kernel_on_update`). So does any package that adds, changes or removes
files under `/usr/lib/udev`, `/usr/share/mkinitfs` or `/usr/lib/firmware`, among others: the
initramfs is rebuilt and flashed. For those, `deploy` does not pause the boot-slot copy as it does
for a kernel. Updating
`vsmart-zangyapro-homeserver` from r14 or older to r15 is such a case.

Each apk that `deploy` installs is also kept on the phone in `/var/lib/active1-apks/`, and it
is pinned by checksum in `/etc/apk/world`, so `apk upgrade` leaves it alone.

## Kernel

| `TOUCH` | Kernel | Updates |
|---|---|---|
| `0` (default) | Nura's `linux-postmarketos-qcom-sdm660` (7.2.15 at the [pinned commit](../pins)): panel and SMB1351 driver (v2) included, no touch | `apk upgrade` |
| `1` | the same recipe plus [`kernel/touch.config`](../kernel/touch.config) and [`kernel/fixes/`](../kernel/fixes), built by you. Nura's `-r2` becomes `-r12x`, where x is `KERNEL_REV` in [`pins`](../pins) | you rebuild it for every kernel update |

A newer Nura kernel with the same setting replaces your touch build unless it is pinned.
`./dev.sh status` warns when `TOUCH=1` and the kernel is unpinned or has no touchscreen.

### Install your touch kernel

```sh
./dev.sh build
./dev.sh deploy build-output/linux-postmarketos-qcom-sdm660-<version>.apk
./dev.sh deploy --yes build-output/linux-postmarketos-qcom-sdm660-<version>.apk
./dev.sh reboot
./dev.sh status
./dev.sh touch-test       # touch the screen while it runs
./dev.sh kernel-ok        # only when everything works
```

`deploy` pauses the [boot-slot copy](#ab-slots-and-rescue) when it installs a kernel, so the
other slot keeps the old, good boot image until you run `kernel-ok`. Have the USB cable at
hand for the first boot of a new kernel.

`deploy` also saves the kernel that runs now to `/var/lib/active1-apks/` on the phone, and stops
if it cannot. Copy that apk and `/boot/boot.img` to `private/rescue/` on your computer.

For a newer kernel: update both commits in [`pins`](../pins), set `KERNEL_REV` to 0, run `./dev.sh setup` and then
the steps above.

### Upgrading Nura's kernel (`TOUCH=0`)

`apk upgrade` does not pause the boot-slot copy. To keep a way back, pause it yourself before
the upgrade, and accept the kernel afterwards:

```sh
sudo systemctl mask --now vsmart-zangyapro-homeserver-boot-slot-mirror.timer   # on the phone
sudo apk upgrade && sudo reboot                                                # on the phone
./dev.sh kernel-ok                                                             # on your computer
```

### Back from your build to Nura's kernel (not tried)

Your build has a higher release number, so name the version once, then drop it:

```sh
sudo apk add linux-postmarketos-qcom-sdm660=<version in the repo>
sudo apk add linux-postmarketos-qcom-sdm660
```

`apk policy linux-postmarketos-qcom-sdm660` shows the versions. Pause the boot-slot copy
first, as above.

## Full flash

`./dev.sh install` makes the image and `./dev.sh export` puts `boot.img` and
`vsmart-zangyapro.img` (the root filesystem, for `userdata`) into `build-output/image/`. The two
belong together: a `boot.img` finds only the root filesystem that was made with it.

### Reflash a phone that runs this repo

Power the phone from a charger of 2 A or more. A weak supply can make it die in a reboot.

```sh
./dev.sh backup              # read the lines that start with !!
./dev.sh reboot fastboot     # SSH is gone from here on
./dev.sh flash               # lists the files, changes nothing
./dev.sh flash --yes         # erases userdata, flashes both, reboots
./dev.sh restore             # over USB, after the boot; needs sshpass
./dev.sh status
./dev.sh lock release
```

- `flash` wants a backup from the last 2 hours. `ACTIVE1_NO_BACKUP=1` skips the check, and
  then `/home` is lost.
- Without SSH (a broken phone), hold Volume Down + Power to reach fastboot.
- `restore` logs in with `IMAGE_USER` and `IMAGE_PASS`. Afterwards the passwords and SSH
  host keys are the ones from the backup again.
- `restore` keeps the new image's own kernel and our packages (profile, display, GPU firmware),
  and reinstalls the other packages of the old system.

**What a backup holds:** Wi-Fi connections, Tailscale state, SSH host keys, the firewall, the
package list, accounts with UID 10000 and up, all of `/home` (without `*.log` in `log/` and
`logs/` folders, `node_modules`, `.next` and `.cache`), and the list of Docker networks and running compose projects.
**Not** in it: named Docker volumes, Docker images, `/etc/systemd` (your drop-ins and masks)
and other files under `/etc`.

### First flash of a stock phone

There is no backup yet:

```sh
ACTIVE1_NO_BACKUP=1 ./dev.sh flash --yes
```

**Save the phone's own partitions.** Vsmart no longer makes phones, so stock images are hard
to find, and `modemst1`, `modemst2`, `fsg` and `fsc` hold the IMEI, which exists nowhere else.
pmOS writes `boot` of the current slot and `userdata`. The Server profile also copies the
boot image to the other slot **15 minutes after the first good boot**, over the stock kernel.
So at the first boot, pause that and copy the partitions off:

```sh
# on the phone
sudo systemctl mask --now vsmart-zangyapro-homeserver-boot-slot-mirror.timer
mkdir stock && cd stock
for p in boot_a boot_b persist modemst1 modemst2 fsg fsc; do
	sudo dd if="$(findfs PARTLABEL=$p)" of="$p.img" bs=1M
done
sha256sum *.img > SHA256SUMS
```

Copy the folder to `private/` on your computer (`scp`), check the sums, delete it on the
phone, then `sudo systemctl unmask --now vsmart-zangyapro-homeserver-boot-slot-mirror.timer`.
`system_a/b`, `vendor_a/b` and `vbmeta_a/b` are not written by pmOS; save them too if you have
the room. Never publish any of these files.

## A/B slots and rescue

- The phone boots from the current slot. A kernel install writes only that slot.
- `qbootctl` marks each good boot as successful. Without that mark the bootloader counts boot
  attempts down and then stops in fastboot (`fastboot set_active a && fastboot reboot` brings
  it back).
- **There is no automatic fallback** once a slot is marked successful: a kernel that hangs is
  booted again and again. (Read from the public Qualcomm bootloader source, not tested on this
  phone.)
- The Server profile keeps the other slot as a copy of a boot image that has run well for
  15 minutes.

To rescue a phone whose new kernel does not work, hold Volume Down + Power, then:

```sh
fastboot set_active b     # or a: the slot that is not the current one
fastboot reboot
```

The old kernel may not find its modules, so expect no Wi-Fi: connect by USB and install a good
kernel apk. `ACTIVE1_PHONE` makes one command use the cable instead of `PHONE_SSH`:

```sh
ACTIVE1_PHONE=<your user>@172.16.42.1 ./dev.sh deploy --no-rescue --allow-downgrade --yes <apk>
```

The kernel that ran before is in `/var/lib/active1-apks/` on the phone. On WSL2, use
`fastboot.exe` for the commands above. Keep the apk of your working
kernel, the profile apk and a copy of the phone's `/boot/boot.img` in `private/rescue/`. That
`boot.img` fits only the installation it was copied from.

## fastboot is slow or does not see the phone

The fastboot in this phone's bootloader has trouble with many USB 3 ports: the phone is not
found, or the flash stops with `Write to device failed`. Use a USB 2.0 port or hub.

- Windows also has a registry workaround (`usbflags` for `18D1D00D0100`: `osvc`,
  `SkipBOSDescriptorQuery`, `SkipContainerIdQuery`). macOS has none.
- USB 2.0 should give about 25-35 MB/s (fastboot prints the time of each part). Much slower
  means a USB 1.1 hub or a bad cable.
- *Untested:* a smaller sparse rootfs image (`pmbootstrap install --sparse`, 1.48 GB raw
  became 714 MB). Recent fastboot may skip empty blocks anyway.
- *Untested:* avoid the bootloader for the root filesystem. Boot with `pmos.debug-shell` and
  `pmos.usb-storage=<userdata device>`, so that Linux shows the storage as a USB disk, and
  write the raw image to it with `dd`.

Sources:
[1](https://forum.sailfishos.org/t/failed-sailfish-flashing-fastboot-device-not-detected/6175),
[2](https://community.e.foundation/t/howto-fix-fastboot-when-using-windows-10-usb-3/33982),
[3](https://forums.ubports.com/post/63528).

# Cheat sheet

From your computer: `./dev.sh help` lists everything, `./dev.sh status` shows the health of the
phone. The rest of this page is for a shell on the phone (`./dev.sh ssh`).

## Packages

```sh
sudo apk add <pkg>
sudo apk del <pkg>
sudo apk upgrade            # the only safe way to upgrade
apk info -vv | grep <pkg>   # installed version
cat /etc/apk/world          # what was installed on purpose
```

> **Never run `apk upgrade -a`, `--available` or `--prune` on this phone.** `-a` and
> `--available` replace pinned or newer local builds with repo versions, the kernel included
> (no touch). `--prune` removes local packages such as the Server profile.

- Plain `apk upgrade` is fine. Packages pinned by checksum (`><Q1...` in `/etc/apk/world`)
  stay. With `TOUCH=1`, check that your kernel is one of them
  ([kernel](flashing.md#kernel)). Before a Nura kernel upgrade, see
  [this](flashing.md#upgrading-nuras-kernel-touch0).
- Over a VPN, run a big upgrade detached, because it can restart the VPN under you:
  `sudo systemd-run --unit=active1-upgrade apk upgrade`, then `journalctl -u active1-upgrade -f`.
- An upgrade that includes OpenSSH can leave `sshd` resetting every new connection. Keep the
  session that runs `apk` open, and run `sudo systemctl restart sshd` when it is done.

## Server profile

Package [`vsmart-zangyapro-homeserver`](../packages/vsmart-zangyapro-homeserver/APKBUILD) plus
one display package: [`vsmart-zangyapro-headless`](../packages/vsmart-zangyapro-headless/APKBUILD) or
[`vsmart-zangyapro-panel`](panel.md).
Unit names start with the package name, for example
`vsmart-zangyapro-homeserver-charge-limit`.

| Unit | What it does | Settings |
|---|---|---|
| `charge-limit` | holds the battery at 70-80 % on a charger; above 85 % it drains to 80 % (only with the [charger driver](smb1351/README.md)). "Not charging" at 80 % is normal | `CHARGE_STOP`, `CHARGE_START`, `CHARGE_INTERVAL`, `CHARGE_DRAIN_MARGIN` (0 = never drain) |
| `little-cores` | everyday work on the power-efficient cores (CPUs 0 and 5-7); all cores while tasks wait for a CPU | `CORES_LITTLE` (`auto`, a list, `off`), `CORES_WIDEN`, `CORES_NARROW`, `CORES_HOLD`, `CORES_INTERVAL` |
| `low-battery` | on battery, powers off cleanly at 5 % or below 3.40 V; the phone boots again when power returns | `LOWBAT_PCT`, `LOWBAT_MV`, `LOWBAT_INTERVAL` |
| `boot-slot-record`, `boot-slot-mirror` | copy a good boot image to the other [slot](flashing.md#ab-slots-and-rescue) | |
| `console-blank` (in the headless package) | turns the panel off after 1 minute | |
| `vsmart-zangyapro-panel` (the panel package) | shows a computer's pictures, dark when it does not answer | `PANEL_BRIGHTNESS`, `PANEL_NIGHT`, `PANEL_NIGHT_BRIGHTNESS`, `PANEL_EVERY`, `PANEL_ROTATE` ([panel.md](panel.md#heat-and-battery)) |

The base package also starts Bluetooth, keeps the Wi-Fi MAC stable and masks `getty@tty1`.

Change a setting with `sudo systemctl edit vsmart-zangyapro-homeserver-charge-limit`:

```
[Service]
Environment=CHARGE_STOP=60 CHARGE_START=50
```

Such drop-ins are not part of a backup.

## Services and logs

```sh
systemctl status <unit>
sudo systemctl restart <unit>
sudo systemctl enable --now <unit>
systemctl --failed
journalctl -u <unit> -n 50
journalctl -b -p err          # errors of this boot
journalctl -k -b -1           # kernel log of the boot before
```

After an unexpected restart, `journalctl --list-boots` and `journalctl -b -1 -n 50`. A log that
stops with no shutdown lines is a hard power-off (flat battery or weak charger). A panic, oops
or watchdog line in the kernel log is a crash: open an issue.

## Power

```sh
sudo reboot
sudo poweroff
```

To fastboot, from your computer: `./dev.sh reboot fastboot`.

## Quick checks

```sh
# Battery (current_now: + charging, - discharging; temp in 0.1 °C)
(cd /sys/class/power_supply/qcom-battery && grep . capacity status voltage_now current_now temp)
# Charger: SDP is a weak computer port, DCP a wall charger
(cd /sys/class/power_supply/pm660-charger && grep . usb_type current_max)
# Temperatures
for z in /sys/class/thermal/thermal_zone*; do echo "$(cat $z/type) $(($(cat $z/temp)/1000))"; done
# Panel
(cd /sys/class/drm/card0-DSI-1 && grep . status modes)
# Boot slots
sudo qbootctl
# Disk, memory
df -h /; free -h; swapon --show
```

GPU check from your computer: [`scripts/gpu_render_drm.sh`](../scripts/gpu_render_drm.sh)
(needs `glmark2` on the phone; `GL_RENDERER` must say FD512).

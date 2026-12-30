# Panel display mode

The panel shows pictures that a computer serves, full screen and view only. Nothing is shown and the
backlight is off unless the computer answers. Reasons: [ADR 0003](adr/0003-panel-display-mode.md).

Package `vsmart-zangyapro-panel` (`provides="vsmart-zangyapro-display=1"`, so it replaces Headless or
a Kiosk). Its parts:

| | |
|---|---|
| `/usr/libexec/vsmart-zangyapro-panel/panel.py` | fetches and draws the pictures (python3, py3-pygame) |
| `vsmart-zangyapro-panel.service` | runs it as the system user `vpanel` (group `video`), `MemoryMax=192M`, `OOMScoreAdjust=500`, brightness [settings](#heat-and-battery) |
| `90-vsmart-zangyapro-panel.rules` | lets group `video` write the backlight's `bl_power`/`brightness` and `fb0/blank`, and read the accelerometer |
| `/home/vpanel/panel.url` | **the address, on the phone only** (root:vpanel, 0640), one line. Without it the panel stays dark. Read again before every request, so a change needs no restart |

## What the computer must serve

One address, asked with `GET` every 3 s while lit (`PANEL_EVERY`) and every 5 s while dark:

| Answer | The phone |
|---|---|
| `200` with `image/png` (and an `ETag`) | draws it, turned the [right way up](#which-way-up) if landscape, scaled to 1080x2160; backlight on at `PANEL_BRIGHTNESS` |
| `304` (it sends `If-None-Match`) | keeps the picture |
| `503` | keeps whatever it shows (the computer is starting) |
| `204` | dark at once (turned off on the computer) |
| `403`, `404` | dark, and logs that the address was refused |
| no answer for 15 s | dark at the next try, at most about 25 s after the last answer (computer off, asleep, no network) |

Each request also carries the phone's own numbers in the header `X-Phone-Stats`, compact JSON under
1 KB, read from `/proc` and `/sys` without privileges: `bat`, `charging`, `plugged`, `bat_temp`, `cpu_temp`
(hottest `cpu*` thermal zone), `cpu` (%), `mem_used`/`mem_total`, `disk_used`/`disk_total` (bytes),
`uptime` (s), `load`. A server may ignore it.

Any program can serve this. PC Monitor (a Windows widget) does it on its Tailscale address, renders a
landscape picture (the phone turns it), and shows the phone's numbers in a card of their own.

## Which way up

With `PANEL_ROTATE=auto` (the default) the phone turns a landscape picture by the accelerometer:
top of the phone to the right or to the left, the picture stays upright. Held upright or lying flat,
it keeps the last way. `right` or `left` fixes it. Leave "flip" off in the computer's layout, or the
picture ends up upside down.

The accelerometer (`qcom-smgr-accel`, through the sensor hub) only has a buffer, and runs at about
200 Hz whatever it is asked. So the panel switches it on for a quarter of a second per look, once a
second, and only while lit. Two looks in a row must agree before it turns. The panel sets the
sensor's scan elements to x, y and z; nothing else on the phone reads it. If the sensor is missing or
fails, the panel looks for it again every 30 s.

`scripts/sensor-test.py` (run as root, with the phone in your hand and
`vsmart-zangyapro-panel` stopped, because only one program can read the sensor) checks touch and the
accelerometer and writes `/tmp/sensor-test.json`. Measured: flat gives about -9.6 on raw z, top to
the left -9.6 on raw y, top to the right +10.0 on raw y, upright +9.7 on raw x
(`in_mount_matrix` is `0, -1, 0; -1, 0, 0; 0, 0, 1`).

## Try it without a package build

On your computer, copy `packages/vsmart-zangyapro-panel/*`, `scripts/panel-try.sh` and
`lib/remote/lock.sh` into one folder on the phone, with the address in a file `panel.url` there. Then:

```sh
ssh -t <phone> 'sudo sh ~/panel-try/panel-try.sh install'   # takes the lock, no reboot
ssh -t <phone> 'sudo sh ~/panel-try/panel-try.sh remove'
```

It installs under `/usr/local` and `/etc`, so remove it before installing the package. To update a
try, copy the files again; `panel.url` is not needed the second time. Headless stays
installed meanwhile; its console blanking does not get in the way. Delete the folder afterwards:
`panel.url` holds the address with its key.

`sudo` asks for a password, so run these in a real terminal. Claude Code's `!` prefix has no terminal,
and `sudo` stops with "A terminal is required to authenticate".

## Heat and battery

Measured on the phone (2026-12-28), with the panel lit and a new picture every 3 seconds:

| Step | Time per picture |
| --- | --- |
| fetch, about 130 KB over Tailscale | about 270 ms, mostly waiting |
| PNG decode, 2160x1080 | about 90 ms |
| rotate for the portrait panel | about 45 ms |

That is about 7 % of one core, under 1 % of the whole chip. The program costs little; the lit
backlight costs more. The service therefore sets it low, and lower at night:

| Variable | Default | Meaning |
| --- | --- | --- |
| `PANEL_BRIGHTNESS` | 35 | percent of the maximum while lit |
| `PANEL_NIGHT` | 22-6 | night hours, local time; empty for none |
| `PANEL_NIGHT_BRIGHTNESS` | 8 | percent during the night hours |
| `PANEL_EVERY` | 3 | seconds between requests while lit |
| `PANEL_ROTATE` | auto | `auto` (accelerometer), `right` or `left` ([which way up](#which-way-up)) |

Change them with `systemctl edit vsmart-zangyapro-panel` (an `[Service]` block with
`Environment=...` lines), then restart the service. The panel is dark whenever the computer is off,
so the backlight is only on while somebody can look at it.

## Look at it

```sh
./dev.sh ssh 'cat /run/vsmart-zangyapro-panel/status'          # {"lit": true, "code": 200, "frames": ...}
./dev.sh ssh 'journalctl -u vsmart-zangyapro-panel -n 30'
./dev.sh ssh 'cat /sys/class/backlight/backlight/brightness'   # of 4095; 1433 = 35 %
```

The journal shows `Couldn't open /dev/input/event*: Permission denied` at start: SDL looks for
keyboards and touch, which a view-only panel does not need. Harmless.

## Install the package

First remove a [try](#try-it-without-a-package-build), and install `py3-pygame` on the phone:
`deploy` works without network, so it cannot fetch it.

```sh
sudo apk add py3-pygame   # on the phone
```

Then, on your computer:

```sh
./dev.sh pkg vsmart-zangyapro-panel
# without --yes it only shows what would happen
./dev.sh deploy --yes --del vsmart-zangyapro-headless build-output/vsmart-zangyapro-panel-<version>.apk
```

Put the address into a file `panel.url` on the phone, and install that (a try has done this already):

```sh
sudo install -m640 -o root -g vpanel panel.url /home/vpanel/panel.url && rm panel.url   # on the phone
```

Then `./dev.sh reboot`: the udev rules and the unit start with the next boot.

That `apk add` can also upgrade `python3` itself (3.14 to 3.15 in December 2026), which other people's Python programs on the phone
may notice: say so when you ask for the OK. Going back works as in
[kiosk.md](kiosk.md#go-back-to-headless).

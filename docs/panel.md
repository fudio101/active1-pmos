# Panel display mode

The panel shows pictures that a computer serves, full screen and view only. Nothing is shown and the
backlight is off unless the computer answers. Reasons: [ADR 0003](adr/0003-panel-display-mode.md).

Package `vsmart-zangyapro-panel` (`provides="vsmart-zangyapro-display=1"`, so it replaces Headless or
a Kiosk). Its parts:

| | |
|---|---|
| `/usr/libexec/vsmart-zangyapro-panel/panel.py` | fetches and draws the pictures (python3, py3-pygame) |
| `vsmart-zangyapro-panel.service` | runs it as the system user `vpanel` (group `video`), `MemoryMax=192M`, `OOMScoreAdjust=500`, brightness [settings](#heat-and-battery) |
| `/etc/udev/rules.d/90-vsmart-zangyapro-panel.rules` | lets group `video` write the backlight's `bl_power` and `brightness`, and read the accelerometer |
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
| no answer, or any other code (`500`, `502`), for 15 s | dark at the next try, at most about 25 s after the last answer (computer off, asleep, no network) |

Each request also carries the phone's own numbers in the header `X-Phone-Stats`, compact JSON under
1 KB, read from `/proc` and `/sys` without privileges: `bat`, `charging`, `plugged`, `bat_temp`, `cpu_temp`
(hottest `cpu*` thermal zone), `cpu` (%), `mem_used`/`mem_total`, `disk_used`/`disk_total` (bytes),
`uptime` (s), `load`. A number the phone cannot read is left out, and `plugged` is only there (`true`)
while a charger is connected. A server may ignore the header.

Any program can serve this. It may render a landscape picture (the phone turns it) and show the phone's
numbers in it. Whoever can reach the address can see the picture, so serve it on a private network or
put a key into the address's query (`?key=...`): the journal leaves only that part out.

## Which way up

With `PANEL_ROTATE=auto` (the default) the phone turns a landscape picture by the accelerometer:
top of the phone to the right or to the left, the picture stays upright. Held upright or lying flat,
it keeps the last way. `right` or `left` fixes it. The computer must not turn the picture as well.

The accelerometer (`qcom-smgr-accel`, through the sensor hub) only has a buffer, and runs at about
200 Hz whatever it is asked. So the panel switches it on for a quarter of a second per look, once a
second, and only while lit. Two looks in a row must agree before it turns. The panel sets the
sensor's scan elements to x, y and z; nothing else on the phone reads it. If the sensor is missing or
fails, the panel looks for it again every 30 s.

`scripts/accel-test.py` checks the accelerometer with the phone in your hand. Measured: flat gives
about -9.6 on raw z, top to the left -9.6 on raw y, top to the right +10.0 on raw y, upright +9.7 on raw x
(`in_mount_matrix` is `0, -1, 0; -1, 0, 0; 0, 0, 1`).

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

Change them with `sudo systemctl edit vsmart-zangyapro-panel` on the phone (an `[Service]` block with
`Environment=...` lines), then `sudo systemctl restart vsmart-zangyapro-panel`. The panel is dark whenever the computer is off,
so the backlight is only on while somebody can look at it.

## Look at it

```sh
./dev.sh ssh 'cat /run/vsmart-zangyapro-panel/status'          # {"lit": true, "code": 200, "frames": ...}
./dev.sh ssh 'journalctl -u vsmart-zangyapro-panel -n 30'
./dev.sh ssh 'cat /sys/class/backlight/backlight/brightness'   # of 4095; 1433 = 35 %
```

Dark with `"code": 0`: the journal says `no address in ...` (put `panel.url` there), or `asking ...`
and nothing more: the computer does not answer. Other codes: the [table](#what-the-computer-must-serve).

`./dev.sh screenshot` shows the text console here, not the picture.

The journal shows `Couldn't open /dev/input/event*: Permission denied` at start: SDL looks for
keyboards and touch, which a view-only panel does not need. Harmless.

## Install the package

Take the lock (`./dev.sh lock take "panel mode"`). First install `py3-pygame` on the phone: `deploy`
works without network, so it cannot fetch it. This can also upgrade `python3` itself (3.14 to 3.15 in
December 2026), which other people's Python programs on the phone may notice: say so when you ask for
the OK.

```sh
sudo apk add py3-pygame   # on the phone
```

Then, on your computer:

```sh
./dev.sh pkg vsmart-zangyapro-panel
# without --yes it only shows what would happen
./dev.sh deploy --del vsmart-zangyapro-headless build-output/vsmart-zangyapro-panel-<version>.apk
./dev.sh deploy --yes --del vsmart-zangyapro-headless build-output/vsmart-zangyapro-panel-<version>.apk
```

Put the address into a file `panel.url` on the phone, and install that:

```sh
sudo install -m640 -o root -g vpanel panel.url /home/vpanel/panel.url && rm panel.url   # on the phone
```

Then `./dev.sh reboot`: the udev rules and the unit start with the next boot. When the panel works,
`./dev.sh lock release`.

Going back: on an image built with Panel, first run `sudo apk add py3-pygame` on the phone, or `deploy`
refuses because it would remove that too. Then the commands in [kiosk.md](kiosk.md#go-back-to-headless), with
`--del vsmart-zangyapro-panel` instead of `--del vsmart-zangyapro-kiosk`.

## New images

Set `DISPLAY_MODE="panel"` in your config before `./dev.sh install`. `restore` keeps the display package
of the new image, so a headless image drops Panel. The backup brings back the address in `/home/vpanel`,
but not your `systemctl edit` settings: set those again. A phone without a restore stays dark until you
put the address there.

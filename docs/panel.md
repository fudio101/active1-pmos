# Panel display mode

The panel shows pictures that a computer serves, full screen and view only. Nothing is shown and the
backlight is off unless the computer answers. Reasons: [ADR 0003](adr/0003-panel-display-mode.md).

Package `vsmart-zangyapro-panel` (`provides="vsmart-zangyapro-display=1"`, so it replaces Headless or
a Kiosk). Its parts:

| | |
|---|---|
| `/usr/libexec/vsmart-zangyapro-panel/panel.py` | fetches and draws the pictures (python3, py3-pygame) |
| `vsmart-zangyapro-panel.service` | runs it as the system user `vpanel` (group `video`), `MemoryMax=192M`, `OOMScoreAdjust=500` |
| `90-vsmart-zangyapro-panel.rules` | lets group `video` write the backlight's `bl_power`/`brightness` and `fb0/blank` |
| `/home/vpanel/panel.url` | **the address, on the phone only** (root:vpanel, 0640). The unit does not start without it |

## What the computer must serve

One address, asked with `GET` every 3 s while lit and every 5 s while dark:

| Answer | The phone |
|---|---|
| `200` with `image/png` (and an `ETag`) | draws it, rotated if landscape, scaled to 1080x2160; backlight on |
| `304` (it sends `If-None-Match`) | keeps the picture |
| `503` | keeps whatever it shows (the computer is starting) |
| `204` | dark at once (turned off on the computer) |
| `403`, `404` | dark, and logs that the address was refused |
| no answer for 15 s | dark (computer off, asleep, no network) |

Each request also carries the phone's own numbers in the header `X-Phone-Stats`, compact JSON under
1 KB, read from `/proc` and `/sys` without privileges: `bat`, `charging`, `plugged`, `bat_temp`, `cpu_temp`
(hottest `cpu*` thermal zone), `cpu` (%), `mem_used`/`mem_total`, `disk_used`/`disk_total` (bytes),
`uptime` (s), `load`. A server may ignore it.

Any program can serve this. PC Monitor (a Windows widget) does it on its Tailscale address, renders a
landscape picture (the phone turns it), and shows the phone's numbers in a card of their own.

## Try it without a package build

On your computer, copy `packages/vsmart-zangyapro-panel/*`, `scripts/panel-try.sh` and
`lib/remote/lock.sh` into one folder on the phone, with the address in a file `panel.url` there. Then:

```sh
ssh -t <phone> 'sudo sh ~/panel-try/panel-try.sh install'   # takes the lock, no reboot
ssh -t <phone> 'sudo sh ~/panel-try/panel-try.sh remove'
```

It installs under `/usr/local` and `/etc`, so remove it before installing the package. Headless stays
installed meanwhile; its console blanking does not get in the way.

## Look at it

```sh
./dev.sh ssh 'cat /run/vsmart-zangyapro-panel/status'          # {"lit": true, "code": 200, "frames": ...}
./dev.sh ssh 'journalctl -u vsmart-zangyapro-panel -n 30'
```

## Install the package

```sh
./dev.sh checksum vsmart-zangyapro-panel
./dev.sh pkg vsmart-zangyapro-panel
./dev.sh deploy --yes --del vsmart-zangyapro-headless build-output/vsmart-zangyapro-panel-<version>.apk
```

`python3` and `py3-pygame` come from the network on first install. Going back works as in
[kiosk.md](kiosk.md#go-back-to-headless).

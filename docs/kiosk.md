# Kiosk display mode

**Not built.** This repo has no kiosk package. This page is the contract a kiosk package must
follow, so that it fits the rest without changes to the base package. A view-only screen is built:
the [Panel](panel.md) mode, which follows the parts of this contract that fit a program without a
browser or a terminal.

A Kiosk shows one full-screen web page on the panel that people can touch. It replaces the
Headless mode; a phone has exactly one display mode. Switching needs no flash.

## Contract

- **Package** `vsmart-zangyapro-kiosk` in `packages/vsmart-zangyapro-kiosk/`, with its own
  `APKBUILD` and version. [`vsmart-zangyapro-headless`](../packages/vsmart-zangyapro-headless/APKBUILD)
  is the model.
- **`provides="vsmart-zangyapro-display=1"`**, exactly `=1`. The base profile depends on this
  name, and the version makes the display packages exclude each other.
- **Own systemd unit on tty1** (`TTYPath=/dev/tty1`). Enable it with a `wants` symlink made by
  the package, as the profile does, with no `[Install]` section.
- **No `getty@tty1` mask** and no file that the base package owns. The base already masks it.
- **An own unprivileged user**, not UID 10000: that account has `sudo`, and often Docker, so a
  browser bug would reach root.
- **A memory limit** (`MemoryMax=`, `MemoryHigh=`) and a positive `OOMScoreAdjust=`, so that
  the browser dies before the server's other work does.
- **The page address stays on the phone.** Read it at run time from a file there, never put it
  into the package or this repo. Keep the file under `/home`, so that a backup saves it. Do not
  start without it.
- **Touch needs `TOUCH=1`** ([your own kernel](flashing.md#kernel)).

## Facts for choosing the parts

From the Alpine package index and the projects' sources (December 2026). **Nothing has been run
on this panel.**

| | cage | sway |
|---|---|---|
| Version in Alpine edge | 0.3.1 | 1.12 |
| On-screen keyboard | **not possible** (no layer-shell, input-method or text-input) | possible: `wvkbd` 0.21.1 (`--auto`) or `squeekboard` 1.43.1 |
| Turn the panel off | no output power control | `output <name> power off` |
| Effort | small | more configuration |

- With cage, typing needs a keyboard inside the web page, or a real keyboard.
- Chromium (159) is packaged. `cog` and `wpewebkit` are not. Whether Chromium makes the
  on-screen keyboard appear by itself is not known.
- cage with Chromium takes about 620 MiB of disk (simulated install). Memory was not measured;
  expect several hundred MB, mostly depending on the page.
- Do not use `postmarketos-ui-cage`: it logs in as UID 10000.
- The Server profile's screen blanking only works for the text console. A kiosk needs its own
  idle rule, or the panel stays lit all day.
- The power key is ignored by `logind` here; bind it in the compositor if you want it.
- A starting point for the unit:
  [cage's systemd guide](https://github.com/cage-kiosk/cage/wiki/Starting-Cage-on-boot-with-systemd).

## Try it on the phone

First install the programs the kiosk depends on, on the phone, as normal signed packages
(`deploy` installs without network). Because you named them yourself, removing the kiosk
later keeps them, and `deploy` does not refuse for that reason.

```sh
# on the phone
sudo apk add cage chromium grim
```

Then, on your computer:

```sh
./dev.sh checksum vsmart-zangyapro-kiosk
./dev.sh pkg vsmart-zangyapro-kiosk
# without --yes it only shows what would happen
./dev.sh deploy --del vsmart-zangyapro-headless build-output/vsmart-zangyapro-kiosk-<version>.apk
./dev.sh deploy --yes --del vsmart-zangyapro-headless build-output/vsmart-zangyapro-kiosk-<version>.apk
./dev.sh reboot
```

## Go back to Headless

```sh
./dev.sh pkg vsmart-zangyapro-headless
./dev.sh deploy --del vsmart-zangyapro-kiosk build-output/vsmart-zangyapro-headless-<version>.apk
./dev.sh deploy --yes --del vsmart-zangyapro-kiosk build-output/vsmart-zangyapro-headless-<version>.apk
./dev.sh reboot
```

Never use `apk add '!name'`: it leaves a line in `/etc/apk/world` that blocks the package
later.

## Look and test from your computer

```sh
./dev.sh screenshot        # uses grim when a Wayland socket exists in /run/user/*/
./dev.sh touch-test        # prints touch events while somebody touches the screen
./dev.sh ssh 'journalctl -u <unit> -n 50'
```

The screenshot of a Wayland kiosk is untested.

## New images

With `DISPLAY_MODE="kiosk"` in your config, `./dev.sh install` builds the kiosk package and puts
it into the image instead of the headless one. `restore` keeps the display package of the new
image, so build with the mode you want.

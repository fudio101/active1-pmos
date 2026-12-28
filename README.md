# Vsmart Active 1 (zangyapro) on mainline Linux

The Vsmart Active 1 (PQ6001, codename `zangyapro`) is an arm64 phone with a Qualcomm SDM660,
4 GB RAM, a 1080x2160 panel and A/B boot slots. This repo runs it on mainline Linux with
[Nura](https://nura.eco) (formerly postmarketOS, Alpine based), mainly as a small home server.

The repo holds one command for build, flash, backup and daily work (`dev.sh`), the Server
profile and display packages, the kernel option and pending kernel patches, one firmware file, docs and
Claude Code skills. The terms used here are in [`CONTEXT.md`](CONTEXT.md).

## What works

| Works | Does not work, or not tried |
|---|---|
| Boot, eMMC, USB network, Wi-Fi, Bluetooth | No audio |
| GPU (Adreno 512), DSI panel | No CPU frequency scaling |
| Charging, battery charge limit, second charger chip | SD card, USB OTG and modem: never tested |
| Touchscreen, with your own kernel build (`TOUCH=1`) | Hardware video encode (decode works) |

Details per block: [`docs/hardware.md`](docs/hardware.md).

## Layout

```
dev.sh            all commands: ./dev.sh help
lib/              what dev.sh runs, on your computer and on the phone
config.example    your settings; the real file is ~/.config/active1/config
pins              the pmaports and pmbootstrap commits that are built, and our kernel build number
kernel/           touch.config and fixes (TOUCH=1), and patches that are not merged yet
packages/         our packages: the Server profile, the headless and panel display packages, GPU firmware for the initramfs
vendor-blobs/     the one firmware file that we host ourselves
scripts/          small helpers
tools/            readers for the wiki and the kernel mailing lists
docs/             documentation
.claude/skills/   Claude Code skills (.claude-plugin/ offers them as a plugin)
private/          yours only, ignored by git: backups, stock dumps, notes
```

## Quick start

Set up your computer first: [`docs/setup.md`](docs/setup.md) (macOS or Linux),
[`docs/windows.md`](docs/windows.md) (Windows).

```sh
mkdir -p ~/.config/active1
cp config.example ~/.config/active1/config && chmod 600 ~/.config/active1/config
# edit it, then:
./dev.sh setup            # get the pinned pmbootstrap and pmaports
./dev.sh build            # build the kernel; does nothing with TOUCH=0
./dev.sh install          # build the image
./dev.sh export           # copy it to build-output/image/
```

Flash a phone that already runs this repo. The first flash of a stock phone is different, so
read [`docs/flashing.md`](docs/flashing.md) before it.

```sh
./dev.sh backup           # flashing erases everything on the phone
./dev.sh reboot fastboot  # somebody must be at the USB cable
./dev.sh flash            # shows what would happen
./dev.sh flash --yes
./dev.sh restore          # after the phone has booted
./dev.sh status
```

## Claude Code skills

The skills are `setup`, `deploy-app`, `operate`, `build` and `flash`.

- **In this checkout:** start Claude Code in the repo root.
- **From another project:** install the plugin, and set `REPO` in your config to this
  checkout. Commands that write files run from there.

  ```
  /plugin marketplace add fudio101/active1-pmos
  /plugin install active1@active1-pmos
  ```

## Docs

| | |
|---|---|
| [Setup](docs/setup.md), [Windows](docs/windows.md) | computer, config, SSH, sharing one phone |
| [Flashing and updating](docs/flashing.md) | flash, restore, kernel updates, rescue |
| [Connecting](docs/connecting.md) | USB, Wi-Fi, Bluetooth |
| [Cheat sheet](docs/cheatsheet.md) | commands on the phone, the Server profile |
| [For app developers](docs/device.md) | what your app can expect from the phone |
| [Kiosk](docs/kiosk.md) | the planned display mode (not built) |
| [Panel](docs/panel.md) | display mode that shows a computer's pictures, view only |
| [Hardware](docs/hardware.md), [porting notes](docs/porting-notes.md), [SMB1351](docs/smb1351/README.md) | technical knowledge |
| [Decisions](docs/adr/) | why things are this way |

## Rules

- **Nothing from this repo is submitted to Nura or postmarketOS.** The work here is
  AI-assisted, and they forbid that.
- **Kernel work goes upstream** to [sdm660-mainline](https://github.com/sdm660-mainline/linux)
  and the kernel mailing lists. Follow their current AI rules, and only a person adds
  `Signed-off-by`. Pending patches: [`kernel/patches/`](kernel/patches/README.md).
- **The repo is public.** Personal data and your own services stay in `private/` or in your
  config. Do not run `git clean` with `-x` here: it can delete your backups.
- **Never rewrite the history or rename the repo.** Nura's firmware package downloads a file
  from a fixed commit of it ([`vendor-blobs/`](vendor-blobs/README.md)).

Issues are on [GitHub](https://github.com/fudio101/active1-pmos/issues). The community also
has a [wiki page](https://wiki.nura.eco/wiki/Vsmart_Active_1_(vsmart-zangyapro)) for the phone.

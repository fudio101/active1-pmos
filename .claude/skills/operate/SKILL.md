---
name: operate
description: Look after the running Vsmart Active 1 phone server (vsmart-zangyapro) - health check, unreachable phone, unexpected reboot, battery and charging, services, package upgrades, user accounts, screenshot, the shared lock.
---

# Operate the Active 1

`DEV` below is `bash ${CLAUDE_SKILL_DIR}/../../../dev.sh`. Several people share this phone, and only somebody beside it with a
USB cable can rescue it.

- `DEV status`: health, and `!!` lines for what needs attention. `DEV ssh '<command>'` for anything else.
- `DEV root '<command>'` runs one command as root with the password from the config, so the password never stands on a command line.
- Facts about the machine (arm64, musl, power, Docker, firewall): `docs/device.md` in the repo.
- **Private notes**: read `private/notes.md` in the checkout (`REPO` in `~/.config/active1/config`) if it exists. It says who runs what here.

## Who may do what

- **Go ahead**: anything read-only, and your user's own containers and home folder.
- **Ask the user first**: `apk add`/`del`/`upgrade`, reboot, restarting Docker (restarts everyone's containers), `/etc`, the
  firewall, sshd, Tailscale, charger settings, user accounts. Then hold the lock: `DEV lock take "<why>"`, and
  `DEV lock release` when the phone is healthy again. `dev.sh` commands that change the phone take the lock themselves; release it after them.
- **Belongs to somebody else**: other people's homes, containers, images and networks. Clean up by name; the `prune` commands
  of Docker delete other people's data.
- The lock is held by somebody else: tell the user who and why, and wait. `lock break` only when the user says so.

## Upgrades

`apk upgrade`, plain. With `-a`, `--available` or `--prune` it would replace our kernel and remove our packages. Simulate first
(`apk upgrade --simulate`), show the user a summary, and run it detached, because it can replace Tailscale under your own connection:
`DEV root 'systemd-run --unit=active1-upgrade apk upgrade'`, then `journalctl -u active1-upgrade`. If `DEV status` says the kernel is pinned,
Nura's newer kernel is skipped on purpose; a new touch kernel comes from the `build` skill.

The simulation lists `linux-postmarketos-qcom-sdm660`: that is a new kernel. Follow "Upgrading Nura's kernel" in `docs/flashing.md`: pause the
boot-slot copy first, somebody beside the phone for the reboot, `DEV kernel-ok` at the end.

## Unreachable

`tailscale status` (on WSL: `tailscale.exe status`). Offline means the phone is off or in its bootloader. It powers off by itself at 5 %
battery during a power cut and starts again when power returns. Report which it is, and stop: only a person beside it can do more.

## After an unexpected reboot

`journalctl --list-boots`, then `journalctl -b -1 -n 50 --no-pager`.
- Ends with a `low-battery` message: power cut, clean.
- Stops in the middle with a time gap: power was lost. An app's data may need checking.
- Panic, oops or watchdog in `journalctl -k -b -1`: a real crash. Show the user those lines without serials, addresses and names,
  and open a GitHub issue (public) if they want one.

## Battery

`charge-limit` holds the battery between 70 and 80 %, so "Not charging" at 80 % is healthy. Below 70 % and still "Discharging", with
`online` 0 on every charger in `/sys/class/power_supply`: the phone gets no power. Tell the user to check the cable and charger; on battery
it powers off at 5 %. Change the limits with a systemd drop-in for
`vsmart-zangyapro-homeserver-charge-limit.service` (variables in the unit file).

## Heat

About 40 to 42 °C idle is normal: there is no CPU frequency scaling. Look at the busiest processes and the panel's backlight before
anything else; the Panel's brightness settings are in `docs/panel.md`. `little-cores` (Server profile) keeps everyday work on
CPUs 0 and 5-7; `journalctl -u vsmart-zangyapro-homeserver-little-cores` shows when it opened all cores. Other people's containers stay as they are unless their owner agrees.

## Accounts

New person: `useradd -m -u <next UID above 10000> -U -s /bin/ash -G wheel,docker <name>`, their public key in
`~/.ssh/authorized_keys`, and a password they set themselves. UIDs from 10000 up are what backup and restore cover. `docker` and `wheel` both mean full root.

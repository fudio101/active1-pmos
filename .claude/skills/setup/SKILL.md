---
name: setup
description: First-time setup for working on the Vsmart Active 1 phone (vsmart-zangyapro) from a new computer or a new person - config file, SSH access, build machine (macOS OrbStack, Windows WSL2, Linux). Also when dev.sh says there is no config.
---

# Set up a computer for the Active 1

`DEV` below is `bash ${CLAUDE_SKILL_DIR}/../../../dev.sh`. The guides it needs are in `docs/` beside it.

1. **System.** `uname -a`: macOS → `docs/setup.md`; WSL2 → `docs/windows.md`, then `docs/setup.md`; Windows without WSL2 →
   `docs/windows.md` first, and run Claude Code inside WSL2 from then on. Done when you are in a supported shell.
2. **Checkout.** Working on the phone's system needs a clone, on the Linux disk (`~/active1-pmos`), not under `/mnt/c`. Only
   deploying apps works from the plugin alone, without a clone.
3. **Config.** Copy `config.example` to `~/.config/active1/config`, mode 600. Ask the user for the values you cannot find:
   their account on the phone, their sudo password (let them type it into the file themselves), the time zone.
4. **SSH.** A `Host vsmart-zangyapro` block in `~/.ssh/config` with their user and key, key login working:
   `ssh -o BatchMode=yes vsmart-zangyapro true`. No route to the phone means they are not on its Tailscale network yet:
   another maintainer invites them. Done when `DEV lock` prints a line about the phone's lock.
   Then copy the phone's own facts into the config: `IMAGE_USER` is the name in `DEV ssh "getent passwd 10000"` (a restore refuses an image
   with another name), `TOUCH` is 1 if `DEV status` shows a touchscreen, and `DISPLAY_MODE` is `panel` if `DEV status` lists
   `vsmart-zangyapro-panel`, else `headless`.
5. **Build machine**, only if they will build: `DEV setup`. The first run downloads for several minutes, so run it in the background.
6. `DEV status` shows the phone's health. Show it to the user.

A step that failed on a system the guide covers is a bug in the guide: offer the user to fix it in a branch and
open a PR (public: no names, addresses or hosts).

# First-time setup

## What you need

- The phone, with a bootloader that accepts `fastboot flash`. This repo does not describe how
  to unlock it.
- A USB cable, a charger of 2 A or more, and a USB 2.0 hub
  ([why](flashing.md#fastboot-is-slow-or-does-not-see-the-phone)).
- A computer: macOS, Linux, or Windows with WSL2.

## 1. Your computer

### macOS with OrbStack

The build needs Linux, so `dev.sh` runs the build commands inside an OrbStack Linux machine
and everything else on the Mac. Keep the checkout in your home folder: the machine sees it
under the same path.

```sh
# Install OrbStack (https://orbstack.dev), then make a build machine:
orb create ubuntu:noble pmb
# Tools used on the Mac side:
brew install --cask android-platform-tools   # fastboot
brew install sshpass                         # used by ./dev.sh restore
```

`python3` is also needed (for screenshots and the touch test). Set `ORB_MACHINE="pmb"` in the
config.

### Linux

```sh
# Debian or Ubuntu
sudo apt-get install git kpartx python3 openssl openssh-client sshpass fastboot
```

The build uses `sudo`. If you run it from a tool with no terminal (Claude Code, for example),
`sudo` cannot ask for a password: run the build commands in your own terminal, or allow
`sudo` without a password.

### Windows

See [`windows.md`](windows.md).

## 2. The config file

```sh
git clone https://github.com/fudio101/active1-pmos.git ~/active1-pmos
cd ~/active1-pmos
mkdir -p ~/.config/active1
cp config.example ~/.config/active1/config && chmod 600 ~/.config/active1/config
```

[`config.example`](../config.example) explains every setting. Check at least `REPO`,
`PHONE_SSH`, `MAINTAINER`, `IMAGE_USER`, `TOUCH`, `TIMEZONE` and, on macOS, `ORB_MACHINE`.

- The file is plain shell. It can hold passwords, so keep it at mode 600.
- In `SSH_KEYS_GLOB`, write your home as `~/`, not `$HOME`: on macOS the build machine has
  another home folder.
- To use another file, set `ACTIVE1_CONFIG=/path/to/file`.

Then:

```sh
./dev.sh setup
./dev.sh build     # only does something with TOUCH=1
./dev.sh install
./dev.sh export
```

Continue with [`flashing.md`](flashing.md).

## 3. SSH alias and key login

`dev.sh` reaches a running phone with `ssh "$PHONE_SSH"` and expects a key, not a password.
Add an entry to `~/.ssh/config`:

```
Host vsmart-zangyapro
    HostName 172.16.42.1        # USB; put a Wi-Fi or VPN name here to reach it that way
    User your-user-on-the-phone
    IdentityFile ~/.ssh/id_ed25519
```

A fresh image has one account, `IMAGE_USER`, with the password `IMAGE_PASS`. `147147` is the
default password of a fresh image and is public, so change it at once:

```sh
ssh-copy-id vsmart-zangyapro     # copies your public key
ssh vsmart-zangyapro passwd      # choose your own password
```

`PHONE_SUDO_PASS` in your config must be your current password on the phone, or empty if your
`sudo` needs none. After a fresh flash, `ssh` complains about a changed host key:
`ssh-keygen -R 172.16.42.1` removes the old one.

To have keys in a new image from the start, set `SSH_KEYS_GLOB`, for example to
`~/.config/active1/keys/*.pub`. They go to the first account.

## Two people, one phone

- **Each has an own account** on the phone, with an own SSH key and password. `PHONE_SSH`,
  `PHONE_SUDO_PASS` and `MAINTAINER` differ between your two config files.
- **`IMAGE_USER` is the same in both configs.** It is the name of the first account
  (UID 10000) on the phone, whoever builds the image. A restore stops if the image has another
  name there.
- **Put both public keys into the image** with `SSH_KEYS_GLOB`, so both can reach a new image.

Add the second account on the phone. Use a UID of 10001 or higher: the backup only saves
accounts from UID 10000 up.

```sh
sudo useradd -m -u 10001 -U -s /bin/ash -G wheel NAME
sudo passwd NAME
sudo addgroup NAME docker        # if Docker is installed
```

**The lock.** Commands that change a running phone take a lock, so that two people do not
change it at the same time. See it with `./dev.sh lock`, and give it back with
`./dev.sh lock release` when you are done. It expires after 2 hours. `./dev.sh lock break`
removes another holder's lock: ask that person first.

A backup holds the secrets of **everybody** on the phone (password hashes, keys, home folders).
It stays in `private/backup/` on the computer of whoever ran it.

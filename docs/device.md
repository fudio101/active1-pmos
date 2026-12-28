# For app developers: what the phone is

Things that do not change from day to day. For the current state run `./dev.sh status`.

## Hardware

- Qualcomm SDM660, 8 cores, **arm64 (aarch64)**. Container images must be `linux/arm64`;
  amd64-only images fail with `exec format error`.
- **3.6 GB RAM** and about 5 GB of zram swap (compressed RAM, not disk). A headless install
  with a few small services leaves about 2.5 GB free.
- One filesystem of about 49 GB for `/`, `/home` and Docker.
- No CPU frequency scaling: the cores stay at the clocks the bootloader set (about 0.6 and
  1.4 GHz), so heavy builds are slow. Build large things elsewhere.
- Two kinds of core, numbered out of order: CPUs 0 and 5-7 are the power-efficient ones
  (`cpu_capacity` 640), CPUs 1-4 the fast ones (1024). At these clocks both run about as fast.
  The Server profile's `little-cores` keeps services, containers and logins on CPUs 0 and 5-7
  and opens all eight while tasks wait for a CPU. A container pinned to CPUs 1-4 alone runs on the
  others meanwhile.
- Wi-Fi and Bluetooth. No audio, no camera, no mobile network.
- About 40 to 42 °C when idle, because of the fixed clocks. A lit screen adds to it; the
  [panel](panel.md#heat-and-battery) keeps its backlight low.
- The screen is dark in Headless mode. In [Panel](panel.md) mode it shows a computer's pictures,
  view only. A [kiosk](kiosk.md) is planned, not built.

## Power

- It lives on a charger. The battery is held between 70 and 80 % on purpose.
- The battery works as a UPS. When it falls to 5 % on battery, the phone **powers off
  cleanly**, and it boots again when power returns.
- A weak charger or a dying battery can still cut it off hard. Write data to disk, and use
  `restart: unless-stopped` in compose files.

## System

- Nura edge (formerly postmarketOS), Alpine based: **musl libc**, `apk` packages, BusyBox tools
  (some GNU options are missing). Containers bring their own libc.
- systemd: `systemctl`, `journalctl`. Kernel log: `journalctl -k`.
- `sudo` is sudo-rs.
- On a shared phone, look at `./dev.sh lock` before you restart or install things, and read
  the [apk rules](cheatsheet.md#packages).

## Network

- **The firewall (nftables) is on.** From outside, SSH is open. A service that runs directly on
  the phone needs a rule of its own in `/etc/nftables.d/`.
- `sshd` does not forward ports, so `ssh -L` fails.

## Docker

Not in a default image. Set `EXTRA_PACKAGES="docker,docker-cli-compose"` before you build, or
on the phone:

```sh
sudo apk add docker docker-cli-compose
sudo systemctl enable docker
sudo systemctl restart nftables && sudo systemctl restart docker   # loads the Docker rule
sudo addgroup "$USER" docker                                       # then log in again
```

- **The firewall only passes bridges whose names start with `docker`.** Compose networks are
  named `br-...` by default, so containers on them cannot reach each other or the internet.
  Name the bridge (15 characters at most):

  ```yaml
  networks:
    default:
      driver_opts:
        com.docker.network.bridge.name: docker-myapp
  ```

- Restarting `nftables` drops Docker's own rules. Restart Docker after it.
- Going by the firewall rules, a published container port is reachable from the whole Wi-Fi
  network (not tested). Do not publish what must stay private.
- A [backup](flashing.md#reflash-a-phone-that-runs-this-repo) saves `/home` and restarts the
  compose projects that were running, but it does **not** save named volumes. Keep data in
  folders under `/home`.

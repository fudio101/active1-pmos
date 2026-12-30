#!/usr/bin/env bash
# Build, install and look after the Vsmart Active 1 (vsmart-zangyapro). One set of commands for
# macOS (builds in an OrbStack machine), Windows (inside WSL2) and Linux. Settings: config.example.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/lib/common.sh"
. "$HERE/lib/build.sh"
. "$HERE/lib/phone.sh"

usage() {
	cat <<'EOF'
Build (on the build machine)
  setup                 get the pinned pmbootstrap and pmaports into the build folder
  build                 build the kernel (only with TOUCH=1; TOUCH=0 uses Nura's)
  pkg <package>         build one package from packages/
  checksum <package>    update the sha512sums of a package after editing its files
  install               build a full image: rootfs + boot
  export                copy the image to build-output/image/

Phone, read only
  status                health, kernel, touch, packages, containers, lock
  ssh [command]         log in, or run one command
  root <command>        run one command as root (take the lock first if it changes something)
  screenshot [file]     save the text console or a Wayland kiosk (not the Panel mode's picture)
  touch-test [seconds]  print touch events while somebody touches the screen

Phone, changes things (these take the lock; flash cannot, take it before the reboot)
  deploy [--yes] [--del <pkg>] [--allow-downgrade] [--no-rescue] <apk>...
                        install local apks; without --yes it only shows what would happen
  reboot [fastboot]     restart the phone (fastboot: only with somebody at the cable)
  kernel-ok             after testing a new kernel: let the boot-slot copy run again
  lock [take <why>|release|break]
  backup                save settings, accounts and /home into private/backup/
  flash [--yes]         write build-output/image/ to a phone in fastboot (erases userdata)
  restore [host]        put the newest backup onto a freshly flashed phone (default: USB)

ACTIVE1_PHONE=<user>@172.16.42.1 ./dev.sh ... uses the USB cable instead of PHONE_SSH for one command.
EOF
}

cmd="${1:-help}"
[ $# -gt 0 ] && shift
case "$cmd" in
	help | -h | --help) usage; exit 0 ;;
	setup | build | pkg | checksum | install | export)
		load_config; in_checkout "$cmd" "$@"; in_builder "$cmd" "$@" ;;
	backup | restore | flash | deploy | screenshot | reboot)
		load_config; in_checkout "$cmd" "$@" ;;
	status | ssh | root | touch-test | kernel-ok | lock)
		load_config ;;
	*) usage >&2; die "unknown command: $cmd" ;;
esac
"cmd_$(echo "$cmd" | tr - _)" "$@"

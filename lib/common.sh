# Shared by dev.sh. Runs on macOS (bash 3.2), WSL2 and Linux.

say() { printf '\033[1;36m== %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m!! %s\033[0m\n' "$*" >&2; }
die() { printf '\033[1;31m!! %s\033[0m\n' "$*" >&2; exit 1; }

DEVICE="vsmart-zangyapro"
KPKG="linux-postmarketos-qcom-sdm660"
PROFILE="$DEVICE-homeserver"
OUT="$HERE/build-output"

host_kind() {
	case "$(uname -s)" in
		Darwin) echo mac ;;
		Linux) if grep -qi microsoft /proc/version 2>/dev/null; then echo wsl; else echo linux; fi ;;
		*) die "unsupported system: use macOS, Linux, or WSL2 on Windows (docs/windows.md)" ;;
	esac
}

load_config() {
	CONFIG="${ACTIVE1_CONFIG:-$HOME/.config/active1/config}"
	[ -f "$CONFIG" ] || die "no config at $CONFIG: copy config.example there and fill it in"
	# tr: a config edited on Windows may have CRLF line ends
	eval "$(tr -d '\r' <"$CONFIG")"
	[ -z "${ACTIVE1_PHONE:-}" ] || PHONE_SSH="$ACTIVE1_PHONE" # one run over another way, such as USB
	: "${REPO:=$HERE}" "${PHONE_SSH:=}" "${PHONE_SUDO_PASS:=}" "${MAINTAINER:=$(id -un)}"
	: "${PHONE_USB_IP:=172.16.42.1}" "${TOUCH:=0}" "${DISPLAY_MODE:=headless}" "${TIMEZONE:=GMT}"
	: "${EXTRA_PACKAGES:=none}" "${IMAGE_USER:=user}" "${IMAGE_PASS:=147147}" "${SSH_KEYS_GLOB:=}"
	: "${ORB_MACHINE:=}" "${BUILD_DIR:=}" "${FASTBOOT:=}" "${FASTBOOT_FLAGS:=}" "${FLASH_STAGE:=}"
	case "$TOUCH" in 0 | 1) ;; *) die "TOUCH must be 0 or 1 in $CONFIG" ;; esac
}

# A plugin copy of this repo lives in Claude's cache and is deleted on updates, so everything that
# writes files runs from the real checkout instead.
in_checkout() {
	[ -e "$HERE/.git" ] && return 0
	[ -e "$REPO/.git" ] && [ -f "$REPO/dev.sh" ] || die "REPO=$REPO in $CONFIG is not a checkout of active1-pmos"
	exec bash "$REPO/dev.sh" "$@"
}

# Build commands need Linux. On macOS they run again inside the OrbStack machine, which sees the
# same paths but has another $HOME, so the config path is passed along.
in_builder() {
	[ "$(host_kind)" = mac ] || return 0
	[ -n "$ORB_MACHINE" ] || die "set ORB_MACHINE in $CONFIG (docs/setup.md)"
	exec orb run -m "$ORB_MACHINE" env ACTIVE1_CONFIG="$CONFIG" ACTIVE1_KEYS_HOME="$HOME" bash "$HERE/dev.sh" "$@"
}

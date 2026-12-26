# Phone half of dev.sh. Runs on the maintainer's own machine (macOS, WSL2 or Linux).

BACKUP_DIR="$HERE/private/backup"

need_phone() { [ -n "$PHONE_SSH" ] || die "set PHONE_SSH in $CONFIG"; }

ON_IMAGE=0 # 1 = talk to a freshly flashed phone: password login, unknown host key
phone_ssh() {
	if [ "$ON_IMAGE" = 1 ]; then
		SSHPASS="$IMAGE_PASS" sshpass -e ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
			-o LogLevel=ERROR -o ConnectTimeout=10 -o PubkeyAuthentication=no "$TARGET" "$@"
	else
		ssh -o ConnectTimeout=10 "$PHONE_SSH" "$@"
	fi
}

quote() { local a; for a in "$@"; do printf "'%s' " "$(printf '%s' "$a" | sed "s/'/'\\\\''/g")"; done; }

# Run a script from lib/remote on the phone: as the login user, or as root. The script goes over
# as a file, so the sudo password is the only thing on stdin and never shows up in `ps`.
phone_user() { local s="$1"; shift; phone_ssh "sh -s -- $(quote "$@")" <"$HERE/lib/remote/$s"; }
phone_root() {
	local s="$1" d pass="$PHONE_SUDO_PASS" sudo="sudo -S -p ''"
	shift
	[ "$ON_IMAGE" = 1 ] && pass="$IMAGE_PASS"
	[ -n "$pass" ] || sudo="sudo -n"
	d="$(phone_ssh 'umask 077; mktemp -d /tmp/active1.XXXXXX')" || die "cannot reach the phone ($PHONE_SSH)"
	# "|| die" everywhere: callers use "phone_root ... ||", which switches set -e off in here.
	phone_ssh "cat >$d/run.sh" <"$HERE/lib/remote/$s" || die "cannot copy $s to the phone (disk full?)"
	printf '%s\n' "$pass" | phone_ssh "$sudo sh $d/run.sh $(quote "$@"); rc=\$?; rm -rf $d; exit \$rc"
}

# ---- lock: one person or Claude session changes the phone at a time ----
# The holder name includes the Claude session, so two sessions of one person also exclude each other.
lock_who() { echo "$MAINTAINER${CLAUDE_CODE_SESSION_ID:+/$(echo "$CLAUDE_CODE_SESSION_ID" | cut -c1-8)}"; }
lock_take() { phone_root lock.sh take "$(lock_who)" "$1" >&2 || die "the phone is locked by somebody else (./dev.sh lock)"; }

cmd_lock() {
	need_phone
	case "${1:-show}" in
		show) phone_user lock.sh show ;;
		take) lock_take "${2:?why do you need the phone?}" ;;
		release) phone_root lock.sh release "$(lock_who)" ;;
		break) phone_root lock.sh break "$(lock_who)" ;;
		*) die "lock [take <why>|release|break]" ;;
	esac
}

# ---- read only ----
cmd_status() { need_phone; phone_user status.sh "$TOUCH"; }
cmd_root() { need_phone; [ $# -gt 0 ] || die "root <command>"; phone_root root.sh "$*"; }
cmd_ssh() { need_phone; if [ $# -gt 0 ]; then phone_ssh "$*"; else ssh "$PHONE_SSH"; fi; }

cmd_screenshot() {
	need_phone
	local f="${1:-$OUT/screenshot-$(date +%Y%m%d-%H%M%S).png}"
	mkdir -p "$(dirname "$f")"
	phone_root screenshot.sh | python3 "$HERE/lib/fb2png.py" >"$f" || { rm -f "$f"; die "no screenshot"; }
	echo "$f"
}

cmd_touch_test() {
	need_phone
	say "touch the screen now"
	phone_root touch.sh "${1:-20}" | python3 "$HERE/lib/touchdump.py"
}

# ---- changes the phone ----
cmd_deploy() {
	need_phone
	local yes=0 down=0 rescue=1 del="" names="" f n
	while [ $# -gt 0 ]; do
		case "$1" in
			--yes) yes=1 ;;
			--allow-downgrade) down=1 ;;
			--no-rescue) rescue=0 ;;
			--del) del="${2:?package}"; shift ;;
			-*) die "unknown option $1" ;;
			*) break ;;
		esac
		shift
	done
	[ $# -gt 0 ] || die "which apk files? see build-output/"
	for f in "$@"; do [ -f "$f" ] || die "no file $f"; done
	[ "$yes" = 0 ] || lock_take "deploy $*"
	local d; d="$(phone_ssh 'umask 077; mktemp -d /var/tmp/active1-apks.XXXXXX')"
	for f in "$@"; do
		n="$(basename "$f")"
		phone_ssh "cat >$d/$(quote "$n")" <"$f" || die "cannot copy $n to the phone (disk full?)"
		names="$names $n"
	done
	# shellcheck disable=SC2086 # apk file names have no spaces
	phone_root deploy.sh "$d" "$yes" "$down" "$rescue" "$del" $names
	[ "$yes" = 1 ] || say "nothing was changed: run it again with --yes to install"
}

cmd_kernel_ok() { need_phone; lock_take "kernel check"; phone_root kernel-ok.sh "$TOUCH"; }

cmd_reboot() { # [fastboot]
	need_phone
	case "${1:-}" in "" | fastboot) ;; *) die "reboot [fastboot]" ;; esac
	lock_take "reboot ${1:-}"
	# 255: the connection went away, which is the point
	phone_root reboot.sh "${1:-}" || [ $? = 255 ] || die "the phone did not reboot"
}

cmd_backup() {
	need_phone
	(umask 077 && mkdir -p "$BACKUP_DIR") && chmod 700 "$BACKUP_DIR"
	local f; f="$BACKUP_DIR/cfg-$(date +%Y%m%d-%H%M%S).tgz"
	# It holds both maintainers' secrets: password hashes, SSH host keys, WiFi keys, .env files.
	git -C "$HERE" check-ignore -q "$f" || die "$f is not ignored by git, refusing to write secrets there"
	lock_take "backup"
	say "backup -> $f"
	(umask 077; phone_root backup.sh >"$f.part") || { rm -f "$f.part"; die "backup failed"; }
	local list want
	list="$(tar tzf "$f.part")" || die "the archive is broken: $f.part"
	for want in etc/apk/world var/tmp/user-accounts/passwd var/tmp/user-accounts/shadow var/tmp/docker-state/ home/ etc/ssh/ssh_host_ed25519_key; do
		grep -qx "$want" <<<"$list" || die "the archive has no $want: $f.part"
	done
	mv "$f.part" "$f"
	say "saved: $(du -h "$f" | cut -f1), $(tar tzf "$f" | wc -l | tr -d ' ') entries. Read the !! lines above before flashing."
}

newest_backup() { ls "$BACKUP_DIR"/cfg-*.tgz 2>/dev/null | sort | tail -1 || true; }

cmd_restore() {
	local f; f="$(newest_backup)"
	[ -n "$f" ] || die "no backup in $BACKUP_DIR"
	command -v sshpass >/dev/null || die "install sshpass first"
	ON_IMAGE=1
	TARGET="$IMAGE_USER@${1:-$PHONE_USB_IP}"
	say "restore $(basename "$f") -> $TARGET"
	lock_take "restore"
	phone_ssh 'umask 077; cat >/var/tmp/cfg-backup.tgz' <"$f" || die "cannot copy the backup to $TARGET"
	phone_root restore.sh "$KPKG" "$DEVICE"
	# The old host keys are back, so a key pinned for the fresh image is wrong now.
	ssh-keygen -R "${1:-$PHONE_USB_IP}" >/dev/null 2>&1 || true
	say "done. Now: ./dev.sh status"
}

fastboot_bin() {
	if [ -n "$FASTBOOT" ]; then echo "$FASTBOOT"; return; fi
	local n=fastboot c
	[ "$(host_kind)" = wsl ] && n=fastboot.exe
	for c in "$n" "$HERE/platform-tools/$n" "$HERE/private/platform-tools/$n"; do
		command -v "$c" 2>/dev/null && return
	done
	die "fastboot not found: install the Android platform-tools or set FASTBOOT in $CONFIG"
}

flash_path() { # the path fastboot understands
	[ "$(host_kind)" = wsl ] || { echo "$1"; return; }
	[ -n "$FLASH_STAGE" ] || die "set FLASH_STAGE in $CONFIG to a folder Windows can read"
	mkdir -p "$FLASH_STAGE" && cp --sparse=always "$1" "$FLASH_STAGE/" && wslpath -w "$FLASH_STAGE/$(basename "$1")"
}

cmd_flash() {
	local fb boot root n f img="$OUT/image"
	[ -f "$img/boot.img" ] && [ -f "$img/$DEVICE.img" ] || die "no image: ./dev.sh install, then ./dev.sh export"
	f="$(newest_backup)"
	if [ -z "${ACTIVE1_NO_BACKUP:-}" ]; then
		[ -n "$f" ] && [ -n "$(find "$f" -mmin -120)" ] ||
			die "no backup from the last 2 hours. Boot the phone, run ./dev.sh backup, then flash (ACTIVE1_NO_BACKUP=1 skips this and loses /home)"
	fi
	fb="$(fastboot_bin)"
	n="$("$fb" devices | grep -c fastboot || true)"
	[ "$n" = 1 ] || die "$n phones in fastboot, expected 1 (./dev.sh reboot fastboot)"
	ls -la "$img"
	[ "${1:-}" = --yes ] || { say "this erases userdata (everything on the phone). Run it again with --yes"; return; }
	boot="$(flash_path "$img/boot.img")"
	root="$(flash_path "$img/$DEVICE.img")"
	# shellcheck disable=SC2086 # flags are a word list
	"$fb" $FASTBOOT_FLAGS flash boot "$boot" && "$fb" $FASTBOOT_FLAGS flash userdata "$root" && "$fb" reboot ||
		die "flash failed. Do not restart the phone: fix the cable or port and run ./dev.sh flash --yes again"
	say "wait for the phone to boot, then ./dev.sh restore"
}

# Build half of dev.sh. Always runs on Linux.

build_env() {
	B="${BUILD_DIR:-$HOME/active1-build}"
	APORTS="$B/pmaports"
	WORK="$B/work"
	KDIR="$APORTS/device/testing/$KPKG"
	KCONF="config-postmarketos-qcom-sdm660.aarch64"
	. "$HERE/pins"
}

pmb() {
	[ "$(host_kind)" != wsl ] || unmount_below "$WORK"
	(cd "$B/pmbootstrap" && ./pmbootstrap.py -y -c "$B/pmbootstrap.cfg" "$@")
}

# On WSL2 the chroot mounts of one pmbootstrap command stay busy and make the next one fail with
# "umount: target is busy". Nothing runs in them between two commands, so detach them.
unmount_below() { # <dir>
	local m
	# deepest first
	awk -v w="$1/" 'index($2, w) == 1 {print $2}' /proc/mounts | sort -r | while read -r m; do
		sudo umount -l "$m" || warn "cannot detach $m"
	done
}

checkout_pin() { # <url> <dir> <commit>
	[ -d "$2/.git" ] || git clone -q --filter=blob:none --no-checkout "$1" "$2"
	# pmbootstrap reads channels.cfg from origin/main, so keep that branch fetched.
	git -C "$2" cat-file -e "$3^{commit}" 2>/dev/null || git -C "$2" fetch -q origin main
	git -C "$2" checkout -q --force --detach "$3" || die "cannot check out $3 in $2"
}

write_pmb_config() {
	local keys=False glob="$SSH_KEYS_GLOB"
	if [ -n "$glob" ]; then
		keys=True
		# "~" means the home of the person who wrote the config, not the build machine's.
		case "$glob" in "~/"*) glob="${ACTIVE1_KEYS_HOME:-$HOME}/${glob#\~/}" ;; esac
		compgen -G "$glob" >/dev/null || die "SSH_KEYS_GLOB matches no file: $glob"
	fi
	cat >"$B/pmbootstrap.cfg" <<-CFG
		[pmbootstrap]
		aports = $APORTS
		work = $WORK
		device = $DEVICE
		user = $IMAGE_USER
		ui = console
		timezone = $TIMEZONE
		extra_packages = $EXTRA_PACKAGES
		ssh_keys = $keys
		ssh_key_glob = ${glob:-~/.ssh/*.pub}
		auto_zap_misconfigured_chroots = yes

		[providers]

		[mirrors]
	CFG
}

cmd_setup() {
	build_env
	say "build folder: $B"
	mkdir -p "$B" "$WORK"
	local need=""
	for t in git kpartx python3 openssl; do command -v $t >/dev/null || [ -x /sbin/$t ] || need="$need $t"; done
	if [ -n "$need" ]; then
		say "installing:$need"
		sudo apt-get update -qq && sudo apt-get install -y -qq $need
	fi
	checkout_pin https://gitlab.nura.eco/nura/pmbootstrap.git "$B/pmbootstrap" "$PMBOOTSTRAP_COMMIT"
	checkout_pin https://gitlab.nura.eco/nura/pmaports.git "$APORTS" "$PMAPORTS_COMMIT"
	[ -s "$WORK/version" ] || (cd "$B/pmbootstrap" && python3 -c 'import pmb.config; print(pmb.config.work_version)') >"$WORK/version"
	write_pmb_config
	say "ready: pmbootstrap $(pmb --version), pmaports ${PMAPORTS_COMMIT:0:12}"
}

# Put our packages and kernel option into the pinned pmaports. That checkout belongs to dev.sh:
# changes made there by hand are thrown away.
cmd_sync() {
	build_env
	[ -s "$WORK/version" ] || die "run ./dev.sh setup first"
	checkout_pin https://gitlab.nura.eco/nura/pmaports.git "$APORTS" "$PMAPORTS_COMMIT"
	git -C "$APORTS" clean -fdq device/testing
	write_pmb_config
	local p n
	for p in "$HERE"/packages/*/; do
		n="$(basename "$p")"
		(cd "$p" && check_sums) || die "$n: sha512sums do not match, run ./dev.sh checksum $n"
		cp -R "$p" "$APORTS/device/testing/$n"
	done
	if [ "$TOUCH" = 1 ]; then sync_touch_kernel; fi
	say "synced: TOUCH=$TOUCH, DISPLAY_MODE=$DISPLAY_MODE, pmaports ${PMAPORTS_COMMIT:0:12}"
}

sync_touch_kernel() {
	local line key old p
	while read -r line; do
		case "$line" in CONFIG_*) ;; *) continue ;; esac
		key="${line%%=*}"
		grep -q "^$key=\|^# $key is not set" "$KDIR/$KCONF" || die "$key is not in Nura's kernel config any more"
		sed -i "s|^$key=.*|$line|; s|^# $key is not set|$line|" "$KDIR/$KCONF"
	done <"$HERE/kernel/touch.config"
	old="$(sed -n 's/^pkgrel=//p' "$KDIR/APKBUILD")"
	# Above every Nura build of the same version, and easy to recognise as ours: -r2 becomes -r120,
	# and -r121 with KERNEL_REV=1.
	case "$KERNEL_REV" in [0-9]) ;; *) die "KERNEL_REV in pins must be 0 to 9" ;; esac
	sed -i "s/^pkgrel=.*/pkgrel=$((100 + old * 10 + KERNEL_REV))/" "$KDIR/APKBUILD"
	sed -i "s|^[0-9a-f]\{128\}  $KCONF\$|$(sha512sum "$KDIR/$KCONF" | cut -d' ' -f1)  $KCONF|" "$KDIR/APKBUILD"
	# build-fixes: mainline patches that this kernel needs to build with today's Alpine.
	# fixes: patches the phone needs. abuild applies both.
	for p in "$HERE"/kernel/build-fixes/*.patch "$HERE"/kernel/fixes/*.patch; do
		[ -f "$p" ] || continue
		cp "$p" "$KDIR/"
		p="$(basename "$p")"
		! grep -q "^	$p\$" "$KDIR/APKBUILD" || die "two kernel patches are called $p"
		sed -i "/^source=\"/,/^\"/s|^\"\$|\t$p\n\"|; /^sha512sums=\"/,/^\"/s|^\"\$|$(cd "$KDIR" && sha512sum "$p")\n\"|" "$KDIR/APKBUILD"
	done
}

kver() { sed -n 's/^pkgver=//p; s/^pkgrel=/-r/p' "$KDIR/APKBUILD" | tr -d '\n'; }

sums_of() { sed -n '/^sha512sums="/,/^"/p' APKBUILD | sed '1d;$d'; }
check_sums() {
	sums_of | sha512sum -c --quiet || return 1
	# every file named in source= needs a sum, and the other way round
	[ "$(sed -n '/^source="/,/^\t*"/p' APKBUILD | sed '1d;$d' | tr -d '\t ' | sort)" = "$(sums_of | awk '{print $2}' | sort)" ]
}

cmd_checksum() { # <package>: rewrite sha512sums in packages/<package>/APKBUILD
	local d="$HERE/packages/${1:?package name}" f
	cd "$d" || die "no package $1"
	{
		sed '/^sha512sums="/,$d' APKBUILD
		echo 'sha512sums="'
		for f in $(sed -n '/^source="/,/^\t*"/p' APKBUILD | sed '1d;$d'); do sha512sum "$f"; done
		echo '"'
	} >APKBUILD.new && mv APKBUILD.new APKBUILD
	check_sums && say "$1: checksums updated"
}

collect() { # <apk name glob>: newest matching build -> build-output/
	mkdir -p "$OUT"
	local f found=""
	for f in "$WORK"/packages/edge/*/$1; do
		[ -f "$f" ] && cp -f "$f" "$OUT/" && found=1 && echo "  build-output/$(basename "$f")"
	done
	[ -n "$found" ] || die "no build result matches $1"
}

cmd_build() { # the kernel
	cmd_sync
	if [ "$TOUCH" = 0 ]; then
		say "TOUCH=0 uses Nura's own kernel package: nothing to build"
		return
	fi
	local v; v="$(kver)"
	say "building $KPKG $v (touch on)"
	pmb build --arch aarch64 --force "$KPKG"
	collect "$KPKG-$v.apk"
	tar xzOf "$OUT/$KPKG-$v.apk" .PKGINFO 2>/dev/null | grep -E '^(pkgver|pkgdesc) ' || true
	# No grep -q: it stops at the match, tar gets SIGPIPE, and pipefail turns that into a failure.
	tar tzf "$OUT/$KPKG-$v.apk" 2>/dev/null | grep himax_hx83112b >/dev/null || die "the touch module is not in the apk"
	say "touch module is in the apk"
}

cmd_pkg() { # <package>
	local n="${1:?package name, see packages/}"
	[ -d "$HERE/packages/$n" ] || die "no package $n"
	cmd_sync
	pmb build --force "$n"
	local v; v="$(sed -n 's/^pkgver=//p; s/^pkgrel=/-r/p' "$HERE/packages/$n/APKBUILD" | tr -d '\n')"
	collect "$n-$v.apk"
}

cmd_install() { # full image
	local mode="$DEVICE-$DISPLAY_MODE"
	local gpu="$DEVICE-gpu-initramfs"
	local add="$PROFILE,$mode,$gpu" kv=""
	[ -d "$HERE/packages/$mode" ] || die "DISPLAY_MODE=$DISPLAY_MODE needs packages/$mode"
	cmd_pkg "$mode"
	cmd_pkg "$PROFILE"
	cmd_pkg "$gpu"
	if [ "$TOUCH" = 1 ]; then
		kv="$(kver)"
		if [ ! -f "$WORK/packages/edge/aarch64/$KPKG-$kv.apk" ] && [ -f "$OUT/$KPKG-$kv.apk" ]; then
			# a TOUCH=0 image in between removed it from there (see below)
			sudo cp "$OUT/$KPKG-$kv.apk" "$WORK/packages/edge/aarch64/"
			pmb index
		fi
		[ -f "$WORK/packages/edge/aarch64/$KPKG-$kv.apk" ] || die "run ./dev.sh build first (kernel $kv)"
		# The exact version, or a newer Nura kernel without touch would be taken.
		add="$add,$KPKG=$kv"
	elif ls "$WORK"/packages/edge/aarch64/"$KPKG"-*.apk >/dev/null 2>&1; then
		# A leftover touch build has a higher release number and would win.
		sudo rm -f "$WORK"/packages/edge/aarch64/"$KPKG"-*.apk
		pmb index
	fi
	say "image: user $IMAGE_USER, display $DISPLAY_MODE, touch $TOUCH"
	pmb build "device-$DEVICE"
	pmb build "firmware-$DEVICE"
	drop_rootfs
	pmb install --password "$IMAGE_PASS" --add "$add"
	check_rootfs "$kv"
}

# An old rootfs chroot would keep the packages and pins of the last image (other TOUCH or display mode).
# "pmbootstrap install --zap" would do it, but it fails on OrbStack, which does not let go of its emulators.
drop_rootfs() {
	local r="$WORK/chroot_rootfs_$DEVICE"
	[ -d "$r" ] || return 0
	unmount_below "$r"
	# /dev of the build machine is mounted in there: never delete while anything still is.
	awk -v w="$r/" 'index($2, w) == 1 {f=1} END {exit f}' /proc/mounts || die "still mounted below $r, not deleting it"
	sudo rm -rf --one-file-system "$r"
}

check_rootfs() { # [expected kernel version]
	local r="$WORK/chroot_rootfs_$DEVICE" have mod
	have="$(sudo awk -v p="P:$KPKG" '$0==p{f=1} f&&/^V:/{print substr($0,3); exit}' "$r/usr/lib/apk/db/installed" "$r/lib/apk/db/installed" 2>/dev/null)"
	mod="$(sudo find "$r/usr/lib/modules" -name 'himax_hx83112b.ko*' 2>/dev/null | head -1)"
	[ -n "$have" ] || die "cannot read the kernel version in the image"
	[ -z "$1" ] || [ "$have" = "$1" ] || die "image has kernel $have, expected $1"
	if [ "$TOUCH" = 1 ]; then [ -n "$mod" ] || die "TOUCH=1, but the image has no touch module"; fi
	if [ "$TOUCH" = 0 ]; then [ -z "$mod" ] || die "TOUCH=0, but the image has the touch kernel"; fi
	say "image kernel: $have, touch module: $([ -n "$mod" ] && echo yes || echo no)"
}

cmd_export() {
	build_env
	local d="$B/export" f
	rm -rf "$d" && mkdir -p "$d" "$OUT/image"
	pmb export "$d"
	# pmbootstrap exports links into its chroots; the flash host cannot follow those.
	# The two files belong together, so never leave a new one next to an old one.
	rm -f "$OUT/image/boot.img" "$OUT/image/$DEVICE.img"
	for f in boot.img "$DEVICE.img"; do
		[ -e "$d/$f" ] || die "no $f to export: run ./dev.sh install first"
	done
	for f in boot.img "$DEVICE.img"; do
		cp -L --sparse=always "$d/$f" "$OUT/image/$f"
	done
	ls -la "$OUT/image"
}

# kernel-ok.sh <TOUCH>: accept the running kernel, so the boot-slot copy may run again
KPKG=linux-postmarketos-qcom-sdm660
MIRROR=vsmart-zangyapro-homeserver-boot-slot-mirror.timer
fail() { echo "!! $*"; exit 1; }
rel=$(cat /usr/share/kernel/postmarketos-qcom-sdm660/kernel.release 2>/dev/null)
[ "$rel" = "$(uname -r)" ] || fail "running $(uname -r), but the installed package is $rel: reboot first"
# The release name has no package release in it, but the build number has: -r102 runs as "#103-...".
pkg=$(apk list -I "$KPKG" 2>/dev/null | sed -n 's/^[^ ]*-r\([0-9]*\) .*/\1/p' | head -1)
case "$(uname -v)" in "#$((pkg + 1))-"*) ;; *) fail "running build $(uname -v | cut -d' ' -f1), but -r$pkg is installed: reboot first" ;; esac
# A package that only changes the initramfs leaves the kernel version alone, so compare the boot
# partition with what boot-slot-record saw at boot.
rec=/run/boot-slot-mirror.sha256
if [ -s "$rec" ]; then
	src=$(findfs PARTLABEL="boot$(qbootctl -x)") && [ -n "$src" ] || fail "cannot find the current boot partition"
	sha256sum <"$src" | cmp -s - "$rec" || fail "the boot partition was written since this boot: reboot and test first"
fi
if [ "$1" = 1 ]; then
	grep -qi himax /proc/bus/input/devices || fail "TOUCH=1, but there is no touchscreen device"
	grep -q "^${KPKG}[><=]" /etc/apk/world || fail "the kernel is not pinned: the next apk upgrade would replace it"
fi
f=$(systemctl --failed --no-legend --plain)
[ -z "$f" ] || fail "failed units: $f"
systemctl unmask "$MIRROR" && systemctl start "$MIRROR"
echo "kernel $(uname -r) accepted, the boot-slot copy is on again"

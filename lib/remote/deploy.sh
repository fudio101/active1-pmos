# deploy.sh <dir with apks> <apply 0|1> <allow downgrade 0|1> <save old kernel 0|1> <package to drop from world or ""> <apk>...
set -u
STORE=/var/lib/active1-apks
KPKG=linux-postmarketos-qcom-sdm660
MIRROR=vsmart-zangyapro-homeserver-boot-slot-mirror.timer
dir="$1" apply="$2" down="$3" rescue="$4" del="$5"
shift 5
trap 'rm -rf "$dir"' EXIT
cd "$dir" || exit 1
fail() { echo "!! $*"; exit 1; }

pgrep -x apk >/dev/null && fail "another apk is running on the phone"
files=""
kernel=0
for f in "$@"; do
	files="$files ./$f"
	case "$f" in linux-*) kernel=1 ;; esac
done

echo "== what would happen =="
# Local files only: --allow-untrusted must never cover something downloaded.
sim=$(apk add --simulate --no-network --allow-untrusted $files ${del:+"!$del"} 2>&1) || { echo "$sim"; fail "apk refuses this"; }
echo "$sim" | grep -vE '^(OK|WARNING|fetch)' || true
bad=$(echo "$sim" | awk -v del="$del" '$2=="Purging" && $3!=del {print}')
[ -z "$bad" ] || fail "this would remove packages: $bad"
if [ "$down" = 0 ] && echo "$sim" | grep -q ' Downgrading '; then
	fail "this would downgrade a package (--allow-downgrade if that is what you want)"
fi
[ "$apply" = 1 ] || exit 0

echo "== install =="
mkdir -p "$STORE"
# An empty or cut world file would later make apk remove everything, so check the copy.
cp /etc/apk/world "$STORE/world.before" && cmp -s /etc/apk/world "$STORE/world.before" ||
	fail "cannot save /etc/apk/world (disk full?), nothing was changed"
if [ "$kernel" = 1 ] && [ "$rescue" = 1 ]; then
	# If the new kernel has no network, the old one must already be on the phone.
	old=$(apk list -I "$KPKG" 2>/dev/null | sed -n 's/ .*//p' | head -1)
	if [ -n "$old" ] && [ ! -s "$STORE/$old.apk" ]; then
		# fetch takes no version, so look whether the repository still has the running one
		mkdir -p old && apk fetch -q -o old "$KPKG" && [ -s "old/$old.apk" ] && cp "old/$old.apk" "$STORE/" ||
			fail "cannot save the running kernel ($old.apk) to $STORE for a rescue. Put it there by hand, or use --no-rescue. Nothing was changed"
	fi
	echo "old kernel for a rescue: $STORE/$old.apk"
fi
for f in "$@"; do cp "$f" "$STORE/" || fail "cannot copy $f to $STORE (disk full?), nothing was changed"; done
if [ "$kernel" = 1 ]; then
	# Without this, the untested kernel would be copied over the good one 15 min after the boot.
	systemctl mask --now "$MIRROR" && echo "boot-slot copy is paused until ./dev.sh kernel-ok"
fi
if [ -n "$del" ]; then apk del "$del" >/dev/null || fail "cannot drop $del"; fi
if ! apk add --no-network --allow-untrusted $files; then
	cp /etc/apk/world "$STORE/world.after"
	cp "$STORE/world.before" /etc/apk/world
	# The old pins only make sense while the old packages are still the installed ones.
	if apk add --simulate --no-network >/dev/null 2>&1; then
		fail "install failed, /etc/apk/world was put back"
	fi
	cp "$STORE/world.after" /etc/apk/world
	fail "the package IS installed, but one of its scripts failed (see above). Do NOT reboot. Fix the cause, then run apk fix <package>"
fi
systemctl daemon-reload
echo "== pinned in /etc/apk/world =="
grep '><' /etc/apk/world
[ "$kernel" = 0 ] || echo "Next: reboot, test, then ./dev.sh kernel-ok"

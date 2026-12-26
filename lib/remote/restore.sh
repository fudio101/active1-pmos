# restore.sh <kernel package> <device>: put /var/tmp/cfg-backup.tgz onto a freshly flashed phone (root)
set -u
KPKG="$1" DEVICE="$2" T=/var/tmp/cfg-backup.tgz
A=/var/tmp/user-accounts D=/var/tmp/docker-state
trap 'rm -rf $T $A $D' EXIT
note() { echo "!! $*"; }

echo "== check =="
rm -rf $A $D
tar xzf $T -C / var/tmp/user-accounts var/tmp/docker-state || exit 1
want=$(awk -F: '$3==10000{print $1}' $A/passwd) have=$(awk -F: '$3==10000{print $1}' /etc/passwd)
if [ -n "$want" ] && [ "$want" != "$have" ]; then
	note "UID 10000 is '$have' in this image but '$want' in the backup: build the image with IMAGE_USER=$want"
	exit 1
fi
# The installed display package, whatever its name (headless, a kiosk).
display=$(apk list -I -P "$DEVICE-display" 2>/dev/null | sed -n 's/^<[^>]*> //; s/-[^-]*-r[0-9]* .*//p' | head -1)
[ -n "$display" ] || display="$DEVICE-headless"
# This image's own kernel and packages stay as they are: their pins must survive the old world file.
ours="^($KPKG|$DEVICE-homeserver|$DEVICE-gpu-initramfs|$display)([<>=~].*)?\$"
keep=$(grep -E "$ours" /etc/apk/world)

echo "== files =="
# The old world never goes over the live one: after an interrupted run, the next one would take the old
# system's pins for this image's own.
oldworld=$(mktemp)
tar xzOf $T etc/apk/world >"$oldworld" && [ -s "$oldworld" ] || exit 1
tar xzf $T -C / --exclude=etc/apk/world || exit 1
echo "== sshd: old host keys =="
# Early, so an interruption later does not leave the phone with the image's keys.
chown root:root /etc/ssh/ssh_host_* && chmod 600 /etc/ssh/ssh_host_*_key
systemctl reload sshd 2>/dev/null || note "sshd reload failed: the old host keys apply after a reboot"

echo "== WiFi (apk needs the internet) =="
chown root:root /etc/NetworkManager/system-connections/* && chmod 600 /etc/NetworkManager/system-connections/*
systemctl restart NetworkManager
i=0; while [ $i -lt 30 ] && ! nmcli -t -f STATE g 2>/dev/null | grep -q '^connected'; do sleep 2; i=$((i + 1)); done
nmcli -t -f STATE g
if grep -q '0\.250\.250\.' /etc/resolv.conf 2>/dev/null; then
	# OrbStack hands this resolver to the phone over USB; it only works inside OrbStack.
	rm -f /etc/resolv.conf; printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' >/etc/resolv.conf
fi
i=0; while [ $i -lt 20 ] && ! nslookup cdn.alpinelinux.org >/dev/null 2>&1; do sleep 2; i=$((i + 1)); done

echo "== packages =="
i=0; while [ $i -lt 30 ] && pgrep -x apk >/dev/null; do sleep 2; i=$((i + 1)); done
apk update
# Pins of local builds from the old system never match this image, so take names only, and only
# names that exist: one unknown name makes the whole apk add fail.
new=$(mktemp)
cat /etc/apk/world "$oldworld" | grep -vE '^(#|!|$)' | sed 's/[<>=~].*//' | sort -u | while read -r p; do
	echo "$p" | grep -qE "$ours" && continue
	if apk info -e "$p" >/dev/null 2>&1 || [ -n "$(apk search -x "$p" 2>/dev/null)" ]; then echo "$p"; else note "skipped, not in any repository: $p" >&2; fi
done >"$new"
[ -z "$keep" ] || echo "$keep" >>"$new"
cat "$new" >/etc/apk/world; rm -f "$new" "$oldworld"
ok=""
for i in 1 2 3; do apk fix --depends >/dev/null 2>&1; apk add && { ok=1; break; }; sleep 5; done
[ -n "$ok" ] || note "apk add still fails after 3 tries, see above"
echo "kept from this image:"; echo "$keep" | sed 's/^/  /'

echo "== accounts =="
while IFS=: read -r name _ uid gid _ home shell; do
	gname=$(awk -F: -v g="$gid" '$3 == g {print $1; exit}' $A/group)
	awk -F: -v g="$gid" '$3 == g {f=1} END {exit !f}' /etc/group || groupadd -g "$gid" "${gname:-$name}"
	id "$name" >/dev/null 2>&1 || useradd -M -u "$uid" -g "$gid" -d "$home" -s "$shell" "$name"
	for g in $(awk -F: -v u="$name" '$1 == u {print $2}' $A/groups | tr , ' '); do
		grep -q "^$g:" /etc/group && addgroup "$name" "$g" 2>/dev/null
	done
	echo "  $(id "$name")"
done <$A/passwd

echo "== firewall and Docker =="
systemctl enable nftables 2>/dev/null; systemctl restart nftables
if command -v dockerd >/dev/null; then
	# The firewall restart drops Docker's own rules; a Docker restart puts them back.
	systemctl enable docker 2>/dev/null; systemctl restart docker
	i=0; while [ $i -lt 30 ] && ! docker info >/dev/null 2>&1; do sleep 1; i=$((i + 1)); done
	while IFS='|' read -r name br internal; do
		docker network inspect "$name" >/dev/null 2>&1 </dev/null && continue
		set --
		[ -z "$br" ] || set -- -o "com.docker.network.bridge.name=$br"
		[ "$internal" != true ] || set -- "$@" --internal
		docker network create "$@" "$name" >/dev/null </dev/null && echo "  network $name" || note "network $name failed"
	done <$D/networks
	while IFS='|' read -r proj files; do
		dir=$(dirname "${files%%,*}")
		args=$(printf '%s' "$files" | sed 's/^/-f /; s/,/ -f /g')
		(cd "$dir" 2>/dev/null && docker compose -p "$proj" $args up -d </dev/null) && echo "  $proj is up" ||
			note "$proj failed: cd $dir && docker compose -p $proj $args up -d"
	done <$D/projects
fi
if command -v tailscale >/dev/null; then
	echo "== Tailscale =="
	systemctl enable tailscaled 2>/dev/null; systemctl restart tailscaled; sleep 3
	timeout 30 tailscale up 2>&1 | head -2
fi
# Last, because a second run after an interruption still needs the image's password.
while IFS=: read -r name _; do
	hash=$(awk -F: -v u="$name" '$1 == u {print $2}' $A/shadow)
	[ -z "$hash" ] || usermod -p "$hash" "$name"
done <$A/passwd
rm -f $T
echo "== restore finished. Passwords are the ones from the backup now. =="

# backup.sh: tar.gz of the phone's settings, accounts and homes on stdout, messages on stderr.
#   WiFi, Tailscale state, SSH host keys, firewall, /etc/apk/world, accounts with UID 10000+,
#   linger flags, a list of Docker networks and running compose projects, and all of /home
#   (without *.log in log/ and logs/, node_modules, .next and .cache; other *.log files can be databases). Not covered: named Docker volumes, images, /etc/systemd.
set -f
umask 077
# Fixed names below /: BusyBox tar takes only one -C, and restore.sh reads them from there.
A=/var/tmp/user-accounts D=/var/tmp/docker-state
rm -rf "$A" "$D"
mkdir "$A" "$D" || exit 1
trap 'rm -rf "$A" "$D"' EXIT
exec 3>&1 1>&2 # only tar writes to the real stdout

# Only the lines of people's accounts, so a fresh image keeps its own system accounts.
awk -F: '$3 >= 10000 && $3 < 60000' /etc/passwd >"$A/passwd"
: >"$A/shadow"; : >"$A/group"; : >"$A/groups"
while IFS=: read -r name _ _ gid _; do
	grep "^$name:" /etc/shadow >>"$A/shadow"
	awk -F: -v g="$gid" '$3 == g' /etc/group >>"$A/group"
	echo "$name:$(id -Gn "$name" | tr ' ' ,)" >>"$A/groups"
done <"$A/passwd"
echo "accounts: $(cut -d: -f1 "$A/passwd" | tr '\n' ' ')"

# Compose creates its own networks again; the ones made by hand must be listed. The bridge name is
# kept because the firewall only lets bridges named docker* through.
DK="timeout 30 docker" # a stuck dockerd must not block the backup
if $DK info >/dev/null 2>&1; then
	for n in $($DK network ls --filter driver=bridge --format '{{.Name}}'); do
		[ "$n" = bridge ] && continue
		$DK network inspect -f '{{.Name}}|{{index .Labels "com.docker.compose.network"}}|{{index .Options "com.docker.network.bridge.name"}}|{{.Internal}}' "$n"
	done | awk -F'|' '$2 == "" {print $1 "|" $3 "|" $4}' >"$D/networks"
	$DK ps --format '{{.Label "com.docker.compose.project"}}|{{.Label "com.docker.compose.project.config_files"}}' |
		awk -F'|' '$1 != ""' | sort -u >"$D/projects"
	echo "Docker: restore will start these again"
	sed 's/^/  network /' "$D/networks"
	while IFS='|' read -r proj files; do
		echo "  project $proj: $files"
		for f in $(echo "$files" | tr , ' '); do
			[ -f "$f" ] || echo "!! $proj: $f does not exist any more, its restore will fail"
			case "$f" in /home/*) ;; *) echo "!! $proj: $f is outside /home and not in this backup" ;; esac
		done
	done <"$D/projects"
	[ -s "$D/projects" ] || echo "!! no compose project is running: restore will start none"
	vols=$($DK volume ls -q | tr '\n' ' ')
	[ -z "$vols" ] || echo "!! named Docker volumes are NOT in this backup: $vols"
elif command -v docker >/dev/null; then
	echo "!! docker does not answer: restore will start no containers"
fi

set --
for p in etc/NetworkManager/system-connections var/lib/tailscale etc/nftables.nft etc/nftables.d \
	etc/apk/world var/lib/systemd/linger home; do
	[ -e "/$p" ] && set -- "$@" "$p"
done
set +f
for k in /etc/ssh/ssh_host_*_key /etc/ssh/ssh_host_*_key.pub; do [ -f "$k" ] && set -- "$@" "${k#/}"; done
set -f
tar czf - --exclude='*/log/*.log' --exclude='*/logs/*.log' --exclude='*/node_modules' --exclude='*/.next' --exclude='*/.cache' \
	-C / var/tmp/user-accounts var/tmp/docker-state "$@" >&3
rc=$?
# 1 = a file changed or went away while it was read (databases of running apps). BusyBox tar also says 1
# for a missing path, so dev.sh checks the archive's content afterwards.
[ $rc -le 1 ] || { echo "!! tar failed ($rc)"; exit $rc; }
[ $rc = 0 ] || echo "note: some files changed while they were read"
exit 0

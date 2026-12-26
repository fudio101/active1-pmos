# lock.sh show | take <who> <why> | release <who> | break <who>
L=/var/lib/active1-lock
TTL=7200
now=$(date +%s)
read_lock() { who=""; since=0; why=""; [ -r "$L/info" ] && { read -r since who; read -r why; } <"$L/info"; [ -n "$since" ] || since=0; }
write_lock() { printf '%s %s\n%s\n' "$now" "$1" "$2" >"$L/info.new" && chmod 644 "$L/info.new" && mv "$L/info.new" "$L/info"; }
describe() { echo "$who, since $(date -d "@$since" '+%F %H:%M' 2>/dev/null || echo "$since"): $why"; }

case "$1" in
show)
	[ -d "$L" ] || { echo "phone lock: free"; exit 0; }
	read_lock
	if [ $((now - since)) -gt $TTL ]; then echo "phone lock: expired, $(describe)"; else echo "phone lock: HELD by $(describe)"; fi
	;;
take)
	if mkdir "$L" 2>/dev/null; then chmod 755 "$L"; write_lock "$2" "$3"; echo "phone lock: taken by $2"; exit 0; fi
	read_lock
	[ -n "$who" ] || { sleep 2; read_lock; } # another take is just writing its name
	if [ "$who" = "$2" ]; then write_lock "$2" "$3"; exit 0; fi
	if [ $((now - since)) -gt $TTL ]; then
		echo "!! phone lock: taking over an expired lock of $(describe)"
		write_lock "$2" "$3"
		exit 0
	fi
	echo "!! phone lock: HELD by $(describe)"
	exit 1
	;;
release)
	[ -d "$L" ] || { echo "phone lock: free"; exit 0; }
	read_lock
	[ "$who" = "$2" ] || { echo "!! phone lock: not yours, HELD by $(describe)"; exit 1; }
	rm -rf "$L"; echo "phone lock: released"
	;;
break)
	read_lock
	rm -rf "$L"; echo "phone lock: broken by $2, was $(describe)"
	;;
esac

# status.sh <TOUCH>: read-only health snapshot. Needs no root, changes nothing.
K=linux-postmarketos-qcom-sdm660
ps1() { cat "/sys/class/power_supply/$1/$2" 2>/dev/null || echo "?"; }
echo "== host =="
echo "uptime: $(uptime)"
echo "boots:"; journalctl --list-boots --no-pager 2>/dev/null | tail -3 | sed 's/^/  /'
echo "== kernel / touch =="
v=$(apk info -v 2>/dev/null | sed -n "s/^$K-\([0-9]\)/\1/p")
echo "running:   $(uname -r), package $v"
pin=$(grep "^${K}[><=]" /etc/apk/world)
if [ -n "$pin" ]; then echo "pinned:    yes"; else echo "pinned:    no (apk upgrade follows Nura's kernel)"; fi
if grep -qi himax /proc/bus/input/devices 2>/dev/null; then touch=yes; else touch=no; fi
echo "touch:     $touch"
if [ "$1" = 1 ]; then
	[ "$touch" = yes ] || echo "!! TOUCH=1 in your config, but this kernel has no touchscreen"
	[ -n "$pin" ] || echo "!! TOUCH=1 in your config, but the kernel is not pinned: apk upgrade will drop touch"
fi
echo "== profile =="
apk info -v 2>/dev/null | grep '^vsmart-zangyapro' | sed 's/^/  /'
systemctl is-enabled vsmart-zangyapro-homeserver-boot-slot-mirror.timer 2>/dev/null | grep -q masked && echo "!! boot-slot copy is paused (./dev.sh kernel-ok)"
[ -r /var/lib/active1-lock/info ] && { echo "== lock =="; sed 's/^/  /' /var/lib/active1-lock/info; }
echo "== memory / disk =="
free -m | sed 's/^/  /'
df -h / | sed 's/^/  /'
echo "== power =="
echo "battery: $(ps1 qcom-battery capacity)% $(ps1 qcom-battery status)"
echo "charger: online=$(ps1 pm660-charger online) type=$(ps1 pm660-charger usb_type) behaviour=$(ps1 pm660-charger charge_behaviour)"
echo "== temperature (deg C, hottest 5 zones) =="
for z in /sys/class/thermal/thermal_zone*; do
	t=$(cat "$z/temp" 2>/dev/null) || continue
	echo "$((t / 1000)) $(cat "$z/type")"
done | sort -rn | head -5 | sed 's/^/  /'
echo "== failed system units =="
systemctl --failed --no-legend --plain 2>/dev/null | sed 's/^/  /'
echo "  (end)"
echo "== containers =="
docker ps -a --format '  {{.Names}}	{{.Image}}	{{.Status}}	{{.Ports}}' 2>/dev/null || echo "  (no docker access)"
echo "== listening TCP ports =="
ss -Htln 2>/dev/null | awk '{print $4}' | sort -u | tr '\n' ' '; echo

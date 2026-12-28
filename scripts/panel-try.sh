#!/bin/sh
# Try display mode "panel" (docs/panel.md) without building its package. Run as root on the phone,
# from a folder that holds packages/vsmart-zangyapro-panel/*, lib/remote/lock.sh and, for install,
# panel.url (the address; it stays on the phone; not needed again once installed):
#   sudo sh panel-try.sh install     # installs under /usr/local and /etc, no reboot
#   sudo sh panel-try.sh remove      # takes it away again (keeps the user and python3/py3-pygame)
# Headless stays installed meanwhile; its console blanking does not disturb the panel. Remove the
# try before installing the vsmart-zangyapro-panel package.
set -eu
cd "$(dirname "$0")"
who="${SUDO_USER:-root}/panel-try"
lib=/usr/local/libexec/vsmart-zangyapro-panel
unit=/etc/systemd/system/vsmart-zangyapro-panel.service
wants=/etc/systemd/system/multi-user.target.wants/vsmart-zangyapro-panel.service
rules=/etc/udev/rules.d/90-vsmart-zangyapro-panel.rules

[ "$(id -u)" = 0 ] || { echo "run it with sudo" >&2; exit 1; }
sh ./lock.sh take "$who" "try display mode panel"
trap 'sh ./lock.sh release "$who"' EXIT

case "${1:-}" in
install)
	[ -s panel.url ] || [ -s /home/vpanel/panel.url ] || { echo "panel.url is missing" >&2; exit 1; }
	apk add python3 py3-pygame
	sh ./vsmart-zangyapro-panel.pre-install
	install -Dm755 panel.py "$lib/panel.py"
	sed "s|/usr/libexec/vsmart-zangyapro-panel/|$lib/|" vsmart-zangyapro-panel.service >"$unit"
	mkdir -p "$(dirname "$wants")"
	ln -sf "$unit" "$wants"
	install -Dm644 vsmart-zangyapro-panel.rules "$rules"
	[ ! -s panel.url ] || install -m640 -o root -g vpanel panel.url /home/vpanel/panel.url
	udevadm control --reload
	udevadm trigger --action=add --subsystem-match=backlight
	udevadm trigger --action=add --subsystem-match=graphics
	udevadm trigger --action=add --subsystem-match=iio
	systemctl daemon-reload
	systemctl restart vsmart-zangyapro-panel
	sleep 3
	systemctl --no-pager --lines=5 status vsmart-zangyapro-panel || true
	;;
remove)
	systemctl stop vsmart-zangyapro-panel 2>/dev/null || true
	rm -f "$wants" "$unit" "$rules"
	rm -rf "$lib"
	systemctl daemon-reload
	udevadm control --reload
	echo "removed; kept the user vpanel, /home/vpanel and python3/py3-pygame"
	;;
*)
	echo "usage: sudo sh panel-try.sh install|remove" >&2
	exit 1
	;;
esac

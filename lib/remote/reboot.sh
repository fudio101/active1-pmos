# reboot.sh ["" | fastboot]
pgrep -x apk >/dev/null && { echo "!! apk is running, not rebooting"; exit 1; }
if [ "$1" = fastboot ]; then
	echo "rebooting into fastboot: SSH is gone until the phone is booted again by cable"
	systemctl reboot --reboot-argument=bootloader
else
	echo "rebooting"
	systemctl reboot
fi

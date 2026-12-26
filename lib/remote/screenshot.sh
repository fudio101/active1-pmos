# screenshot.sh: PNG from a Wayland compositor (needs grim), else the raw text console with a header
for s in /run/user/*/wayland-[0-9]; do
	[ -S "$s" ] || continue
	command -v grim >/dev/null || { echo "!! a compositor is running: apk add grim" >&2; exit 1; }
	u=$(stat -c %U "$s")
	exec su -s /bin/sh "$u" -c "XDG_RUNTIME_DIR=$(dirname "$s") WAYLAND_DISPLAY=$(basename "$s") exec grim -"
done
fb=/sys/class/graphics/fb0
[ -r $fb/stride ] || { echo "!! no framebuffer" >&2; exit 1; }
mode=$(sed -n '1s/^[^:]*:\([0-9]*\)x\([0-9]*\).*/\1 \2/p' $fb/modes)
[ -n "$mode" ] || mode=$(tr ',' ' ' <$fb/virtual_size)
h=${mode#* }
echo "FB $mode $(cat $fb/stride) $(cat $fb/bits_per_pixel)"
dd if=/dev/fb0 bs="$(cat $fb/stride)" count="$h" 2>/dev/null

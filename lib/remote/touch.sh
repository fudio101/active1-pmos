# touch.sh <seconds>: raw input events of the touchscreen on stdout. Installs nothing.
ev=$(awk '/^N:/{t=tolower($0)~/himax|touchscreen/} t&&/^H:/{match($0,/event[0-9]+/); print substr($0,RSTART,RLENGTH); exit}' /proc/bus/input/devices)
[ -n "$ev" ] || { echo "!! no touchscreen device: this kernel has no touch driver" >&2; exit 1; }
echo "reading /dev/input/$ev for $1 s" >&2
timeout "$1" cat "/dev/input/$ev"
exit 0

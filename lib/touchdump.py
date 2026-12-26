"""stdin: raw struct input_event records (64-bit). Prints one line per finger position."""
import struct
import sys

EV_SYN, EV_ABS, SLOT, X, Y, ID = 0, 3, 0x2F, 0x35, 0x36, 0x39
slot, pos, n = 0, {}, 0
changed = set()
while len(rec := sys.stdin.buffer.read(24)) == 24:
    _, _, kind, code, value = struct.unpack("<qqHHi", rec)
    if kind == EV_ABS:
        if code == SLOT:
            slot = value
        elif code == ID:
            print(f"finger {slot}: {'up' if value < 0 else 'down'}", flush=True)
        elif code in (X, Y):
            pos.setdefault(slot, {})[code] = value
            changed.add(slot)
    elif kind == EV_SYN:
        for s in changed:
            n += 1
            print(f"finger {s}: x={pos[s].get(X)} y={pos[s].get(Y)}", flush=True)
        changed.clear()
print(f"{n} positions" if n else "no touch events seen")
sys.exit(0 if n else 1)

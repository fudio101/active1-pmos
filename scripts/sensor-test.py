#!/usr/bin/python3
"""Check touch and the accelerometer, as root, with somebody holding the phone.

    ssh -t <phone> 'sudo python3 ~/sensor-test.py'

Touch: counts input events from the touchscreen for 8 seconds while you touch it.
Accelerometer: averages one second of samples in each position you are asked for.
Writes the result to /tmp/sensor-test.json (readable by everybody) and puts every sensor setting
back as it was.
"""
import glob
import json
import os
import select
import struct
import time

out = {}


def read(p):
    with open(p) as f:
        return f.read().strip()


def write(p, v):
    with open(p, "w") as f:
        f.write(str(v))


def find_input(name):
    for d in glob.glob("/sys/class/input/event*"):
        if name.lower() in read(f"{d}/device/name").lower():
            return "/dev/input/" + os.path.basename(d)
    return None


# --- touch ---
ev = find_input("touch")
out["touch_device"] = ev
if ev:
    input(f"1) Touch and swipe the screen for 8 seconds after Enter ({ev}). Enter: ")
    fd = os.open(ev, os.O_RDONLY | os.O_NONBLOCK)
    n, end = 0, time.time() + 8
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.5)
        if r:
            n += len(os.read(fd, 4096)) // 24  # struct input_event on 64-bit
    os.close(fd)
    out["touch_events"] = n
    print(f"   {n} touch events")

# --- accelerometer ---
acc = None
for d in glob.glob("/sys/bus/iio/devices/iio:device*"):
    if read(f"{d}/name").endswith("accel"):
        acc = d
out["accel_device"] = acc
if acc:
    se = f"{acc}/scan_elements"
    keep = {p: read(p) for p in glob.glob(f"{se}/*_en")}
    keep[f"{acc}/in_accel_sampling_frequency"] = read(f"{acc}/in_accel_sampling_frequency")
    keep[f"{acc}/buffer0/length"] = read(f"{acc}/buffer0/length")
    scale = float(read(f"{acc}/in_accel_scale"))
    out["accel_scale"] = scale
    out["mount_matrix"] = read(f"{acc}/in_mount_matrix")
    dev = "/dev/" + os.path.basename(acc)
    try:
        write(f"{acc}/buffer0/enable", 0)
        for p in keep:
            if p.endswith("_en"):
                write(p, 1 if "accel" in p else 0)
        try:
            write(f"{acc}/in_accel_sampling_frequency", 10)
            out["freq_10_ok"] = read(f"{acc}/in_accel_sampling_frequency")
        except OSError as e:
            out["freq_10_ok"] = f"error {e}"
        write(f"{acc}/buffer0/length", 32)
        positions = ["flat on the table, screen up", "landscape, top of the phone to the LEFT",
                     "landscape, top of the phone to the RIGHT", "portrait, upright"]
        out["positions"] = {}
        for i, pos in enumerate(positions, 2):
            input(f"{i}) Hold the phone {pos}, then Enter: ")
            write(f"{acc}/buffer0/enable", 1)
            fd = os.open(dev, os.O_RDONLY | os.O_NONBLOCK)
            samples, end, first = [], time.time() + 1.5, None
            while time.time() < end:
                r, _, _ = select.select([fd], [], [], 0.5)
                if r:
                    data = os.read(fd, 12 * 64)
                    for k in range(0, len(data) - 11, 12):
                        samples.append(struct.unpack_from("<3i", data, k))
            os.close(fd)
            write(f"{acc}/buffer0/enable", 0)
            if samples:
                avg = [round(sum(s[j] for s in samples) / len(samples) * scale, 3) for j in range(3)]
            else:
                avg = None
            out["positions"][pos] = {"n": len(samples), "xyz": avg}
            print(f"   {len(samples)} samples, average x,y,z = {avg}")
    finally:
        write(f"{acc}/buffer0/enable", 0)
        for p, v in keep.items():
            try:
                write(p, v)
            except OSError:
                pass

with open("/tmp/sensor-test.json", "w") as f:
    json.dump(out, f, indent=1)
os.chmod("/tmp/sensor-test.json", 0o644)
print("Saved /tmp/sensor-test.json")

#!/usr/bin/python3
"""Check the accelerometer, as root, with somebody holding the phone (touch: ./dev.sh touch-test).

    scp scripts/accel-test.py <phone>: && ssh -t <phone> 'sudo python3 ./accel-test.py'

Averages 1.5 seconds of samples in each position you are asked for, prints them in m/s^2 before the
mount matrix, and puts the sensor settings back. Only one program can read the sensor: in Panel mode
stop vsmart-zangyapro-panel first.
"""
import glob
import os
import select
import struct
import sys
import time

POSITIONS = ("flat on the table, screen up", "landscape, top of the phone to the LEFT",
             "landscape, top of the phone to the RIGHT", "portrait, upright")


def read(p):
    with open(p) as f:
        return f.read().strip()


def write(p, v):
    with open(p, "w") as f:
        f.write(str(v))


def sample(acc, seconds=1.5):
    """Raw x, y, z samples (three 32-bit numbers each)."""
    write(f"{acc}/buffer0/enable", 1)
    fd = os.open("/dev/" + os.path.basename(acc), os.O_RDONLY | os.O_NONBLOCK)
    samples, end = [], time.monotonic() + seconds
    try:
        while time.monotonic() < end:
            if select.select([fd], [], [], 0.5)[0]:
                data = os.read(fd, 12 * 64)
                samples += [struct.unpack_from("<3i", data, k) for k in range(0, len(data) - 11, 12)]
    finally:
        os.close(fd)
        write(f"{acc}/buffer0/enable", 0)
    return samples


def main():
    acc = next((d for d in glob.glob("/sys/bus/iio/devices/iio:device*") if read(f"{d}/name").endswith("-accel")), None)
    if not acc:
        sys.exit("no accelerometer")
    scale = float(read(f"{acc}/in_accel_scale"))
    print(f"{read(f'{acc}/name')}, scale {scale}, mount matrix {read(f'{acc}/in_mount_matrix')}")
    write(f"{acc}/buffer0/enable", 0)
    channels = glob.glob(f"{acc}/scan_elements/*_en")
    keep = {p: read(p) for p in [*channels, f"{acc}/buffer0/length"]}
    try:
        for p in channels:
            write(p, 1 if "_accel_" in p else 0)
        write(f"{acc}/buffer0/length", 64)
        for i, position in enumerate(POSITIONS, 1):
            input(f"{i}) Hold the phone {position}, then Enter: ")
            s = sample(acc)
            print(f"   {len(s)} samples, x y z =", *(f"{sum(v) / len(s) * scale:.1f}" for v in zip(*s)))
    finally:
        for p, v in keep.items():
            write(p, v)


if __name__ == "__main__":
    main()

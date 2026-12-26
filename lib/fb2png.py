"""stdin: a PNG (passed through) or 'FB <w> <h> <stride> <bpp>' + raw BGRX pixels. stdout: PNG."""
import struct
import sys
import zlib

data = sys.stdin.buffer.read()
if data[:8] == b"\x89PNG\r\n\x1a\n":
    sys.stdout.buffer.write(data)
    sys.exit()
head, _, raw = data.partition(b"\n")
if not head.startswith(b"FB "):
    sys.exit("no image data")
w, h, stride, bpp = map(int, head.split()[1:])
if bpp != 32 or len(raw) < stride * h:
    sys.exit(f"unsupported framebuffer: {bpp} bpp, {len(raw)} bytes")
rows = bytearray()
for y in range(h):
    line = raw[y * stride : y * stride + w * 4]
    rgb = bytearray(w * 3)
    rgb[0::3], rgb[1::3], rgb[2::3] = line[2::4], line[1::4], line[0::4]
    rows += b"\0" + rgb


def chunk(kind, body):
    return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))


sys.stdout.buffer.write(
    b"\x89PNG\r\n\x1a\n"
    + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    + chunk(b"IDAT", zlib.compress(bytes(rows), 6))
    + chunk(b"IEND", b"")
)

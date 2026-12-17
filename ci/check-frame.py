"""Reject blank/solid or near-blank emulator screenshots without third-party modules."""
import collections
import statistics
import struct
import sys
import zlib
from pathlib import Path

png = Path(sys.argv[1]).read_bytes()
assert png[:8] == b"\x89PNG\r\n\x1a\n", "screencap did not return a PNG"
width, height, depth, kind, _, _, interlaced = struct.unpack_from(">IIBBBBB", png, 16)
assert width > height >= 360 and depth == 8 and kind in (2, 6) and not interlaced, (
    "unexpected screen format", width, height, depth, kind, interlaced
)
bpp = 4 if kind == 6 else 3
chunks = []
offset = 8
while offset + 12 <= len(png):
    size, name = struct.unpack_from(">I4s", png, offset)
    if name == b"IDAT":
        chunks.append(png[offset + 8 : offset + 8 + size])
    offset += size + 12
raw = zlib.decompress(b"".join(chunks))
stride = width * bpp
assert len(raw) == height * (stride + 1), "truncated screen buffer"

def paeth(a, b, c):
    p = a + b - c
    da, db, dc = abs(p - a), abs(p - b), abs(p - c)
    return a if da <= db and da <= dc else b if db <= dc else c

samples = []
rows = collections.Counter()
prev = bytearray(stride)
for y in range(height):
    start = y * (stride + 1)
    filt = raw[start]
    line = bytearray(raw[start + 1 : start + 1 + stride])
    if filt:
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            c = prev[i - bpp] if i >= bpp else 0
            b = prev[i]
            add = a if filt == 1 else b if filt == 2 else ((a + b) // 2) if filt == 3 else paeth(a, b, c)
            line[i] = (line[i] + add) & 255
    prev = line
    if y % 16 == 8:
        for x in range(8, width, 16):
            p = x * bpp
            rgb = tuple(line[p:p + 3])
            samples.append(rgb)
            rows[y // 80, rgb] += 1
colors = collections.Counter(samples)
dominant = colors.most_common(1)[0][1] / len(samples)
luma = [(77 * r + 150 * g + 29 * b) / 256 for r, g, b in samples]
detailed = sum(len({v for row, v in rows if row == i}) >= 12 for i in range((height + 79) // 80))
assert len(colors) >= 70 and dominant < 0.85 and statistics.pstdev(luma) >= 9 and detailed >= 4, (
    f"missing rendered game: colors={len(colors)}, dominant={dominant:.1%}, detailed_bands={detailed}"
)
print(f"Rendered frame {width}x{height}: {len(colors)} sampled colors, {detailed} detailed bands")

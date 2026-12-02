"""Build standalone diagnostic EPROM images, filling unused bytes with FF."""
from pathlib import Path
import sys

size = int(sys.argv[1])
if size not in (16, 32, 64):
    raise SystemExit("Image size must be 16, 32, or 64 KiB")
region = bytearray(b"\xff" * 0x4000)
parts = ((0x0f19, "low.bin", 0xe7),
         (0x1000, "boot.bin", 0x1000),
         (0x2400, "expansion.bin", 0x1b00))
for offset, name, maximum in parts:
    data = (Path("build")/name).read_bytes()
    if len(data) > maximum or (name == "boot.bin" and len(data) != 0x1000):
        raise SystemExit(f"{name} exceeds its diagnostic ROM window")
    region[offset:offset+len(data)] = data
image = region if size == 16 else bytearray(b"\xff"*0x4000) + region
if size == 64:
    image *= 2
Path(sys.argv[2]).write_bytes(image)

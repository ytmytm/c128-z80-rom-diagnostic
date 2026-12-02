"""Verify socket layouts and every unused byte without a reference ROM."""
from pathlib import Path
import re

build = Path("build")
region = bytearray([255] * 16384)
for offset, filename in ((0x0f19, "low.bin"), (0x1000, "boot.bin"), (0x2400, "expansion.bin")):
    data = (build/filename).read_bytes()
    region[offset:offset+len(data)] = data
images = ((16, "C128-U35-Z80-DIAGNOSTIC-16K.bin"),
          (32, "C128DCR-U32-Z80-DIAGNOSTIC-32K.bin"),
          (64, "C128DCR-U32-Z80-DIAGNOSTIC-64K.bin"))
for size, filename in images:
    actual = Path(filename).read_bytes()
    expected = region if size == 16 else bytearray([255]*16384) + region
    if size == 64:
        expected *= 2
    assert len(actual) == size*1024 and actual == expected, filename
assert (build/"vice-kernal.bin").read_bytes() == region
used = int(re.search(r"^rom_used\s+EQU\s+([0-9A-F]+)H", (build/"boot.sym").read_text(), re.M)[1], 16)
assert region[0x1000+used:0x2000] == bytes([255])*(0x1000-used)
print("16/32/64 KiB layouts, duplicate banks and FF padding OK")

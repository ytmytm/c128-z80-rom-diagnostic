"""Exercise the flash slice in stock x128 using its native monitor."""
import os
import re
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

build = Path("build")
sym = dict(re.findall(r"^(\w+)\s+EQU\s+([0-9A-F]+)H", (build/"boot.sym").read_text(), re.M))

# Validate chip layout independently, including all unused FF bytes.
import check_images

def border_probe(symbol_addr, prefix):
    commands = f"break exec ${symbol_addr}\n"
    for page in range(3):
        path = build/f"{prefix}-border-{page}.bin"
        path.unlink(missing_ok=True)
        commands += f'x\nbank io\nbsave "{path.name}" 0 d020 d020\n'
    return commands + "delete\n"

def check_border(prefix):
    values = [(build/f"{prefix}-border-{page}.bin").read_bytes()[0] & 15 for page in range(3)]
    assert values == [(values[0]+i) % 16 for i in range(3)], (prefix, values)

def checkpoint(label):
    return f"break exec ${symbol(label)}\nx\ndelete\n"

def settle_panel(panel):
    # Remain in the keyboard polling loop for several emulated video frames.
    commands = f"break exec ${symbol('wait_panel' if panel in ('attributes_visible', 'help_visible') else 'bitmap_poll')}\n" + "x\n"*64 + "delete\n"
    if panel == "bitmap_visible":
        # Freeze the countdown while comparing multiple interactive patterns.
        # check_countdowns.py verifies the normal unattended transitions.
        commands += "bank ram\n> 3823 ff ff\n"
    return commands

def advance_panel(panel, held_snapshot=False):
    if held_snapshot:
        # The snapshot holds a real Space switch closed. Deselect its row
        # for one CIA read, then reselect it on the next poll.
        return (checkpoint("sample_space") + "bank io\n> dc00 ff\n" +
                checkpoint("sample_space") + "bank io\n> dc00 7f\n> dc01 ef\n> dc03 10\n" +
                checkpoint(panel.replace("visible", "accepted")) + "bank io\n> dc03 00\n")
    # Drive CIA1 PB4 high, allow the ROM to sample release, then drive it low.
    # Keep it low across the transition to exercise held-key handling.
    return ("bank io\n> dc01 ff\n> dc03 10\n" +
            f"break exec ${symbol('wait_panel' if panel in ('attributes_visible', 'help_visible') else 'bitmap_poll')}\nx\nx\ndelete\n" +
            "bank io\n> dc01 ef\n" + checkpoint(panel.replace("visible", "accepted")) +
            "bank io\n> dc03 00\n")

def press_m():
    # Pull CIA1 PB4 low for the PA4 scan, then release before the PA7 (Space) scan.
    return (f"break exec ${sym['check_m']}\nx\ndelete\n"  # first scan released
            + f"break exec ${sym['scan_start']}\nx\ndelete\n"
            + "bank io\n> dc01 ef\n> dc03 10\n"
            + f"break exec ${sym['check_m']}\nx\ndelete\nbank io\n> dc03 00\n")

def run(name, injection="", stop_at=None, optional=None):
    # All runs first reach the keyboard naturally unless explicitly corrupting
    # the initial March pass. Each checkpoint is deleted before the next one.
    early = injection if name == "fault" else ""
    preflight = ""
    if name == "normal":
        preflight = border_probe(sym["page_border_written"], name) + """bank vdc
bsave "page.bin" 0 015e 015f
"""
    commands = f"""cpu z80
{preflight}{early}
break exec ${sym['scan_start']}
x
delete
"""
    ident = 3 if early or preflight else 2
    if name != "normal" and not early:
        if name == "keys":
            commands += 'undump "pressed.vsf"\n'
        else:
            # Isolate the tests below from host keyboard focus / snapshot events.
            commands += f"r pc=${sym['start_extended']}\n"
        if injection:
            commands += injection.replace("ignore 1 ",f"ignore {ident} ") + "\n"
            ident += 1
    if ((name == "keys" and os.getenv("VICE_GUI_CHECK"))
            or name.endswith("-fault") or name == "vic-bitmap"):
        for panel in ("attributes_visible", "help_visible"):
            commands += checkpoint(panel) + settle_panel(panel)
            commands += advance_panel(panel, held_snapshot=name == "keys")
        if not stop_at:
            commands += checkpoint("bitmap_visible") + settle_panel("bitmap_visible")
            commands += advance_panel("bitmap_visible", held_snapshot=name == "keys")
    if optional is not None:
        commands += press_m() + checkpoint("optional_march") + optional + "\n"
    if stop_at:
        commands += checkpoint(stop_at) + settle_panel(stop_at)
        if name == "vic-bitmap":
            commands += 'dump "bitmap-keys.vsf"\n'
        commands += "bank vdc\n"
    else:
        commands += f"""break exec ${sym['scan_start']}
x
x
ignore {ident} 30
x
bank vdc
"""
    if name == "normal":
        commands += 'dump "idle.vsf"\n'
    commands += f"""bsave "{name}.vram" 0 0000 07cf
bank ram
bsave "{name}.vicram" 0 2000 23e7
"""
    verify_font = name in ("normal", "keys", "fault", "checkerboard") or name.startswith("ram")
    if verify_font:
        font_dump = build/f"{name}-vic-font.bin"
        font_dump.unlink(missing_ok=True)
        commands += f'bank ram\nbsave "{font_dump.name}" 0 2800 29ff\n'
    verify_restart = name in ("ram128-vdc16", "vram-fault", "vram-final-fault")
    if verify_restart:
        # Space from the normal menu and from both optional outcomes must
        # restart the bank-0 test and clear the previous results.
        dump = build/f"{name}-restarted.bin"
        dump.unlink(missing_ok=True)
        commands += (f"delete\nbreak exec ${sym['check_m']}\nx\ndelete\n"
                     + "bank io\n> dc01 ef\n> dc03 10\n"
                     + f"break exec ${sym['clear_extended']}\nx\ndelete\nbank io\n> dc03 00\n"
                     + f"break exec ${sym['absent']}\nx\nbank vdc\n"
                     + f'bsave "{dump.name}" 0 0000 0487\n')
        for pass_no in (1, 2):
            page = build/f"{name}-repeat-pass-{pass_no}.bin"
            page.unlink(missing_ok=True)
            commands += (f"delete\nbreak exec ${sym['test_ram']}\nx\ndelete\n"
                         + f"break exec ${sym['up_cell']}\nx\nbank vdc\n"
                         + f'bsave "{page.name}" 0 0000 018f\n')
    commands += "quit\n"
    for ext in ("vram","vicram"):
        (build/f"{name}.{ext}").unlink(missing_ok=True)
    run_monitor(name, commands)
    if verify_font:
        start = int(sym["glyphs"], 16)
        glyphs = (build/"boot.bin").read_bytes()[start:start+512]
        assert (font_dump.read_bytes() == glyphs) == (name not in ("fault", "checkerboard")), name
    if verify_restart:
        data = dump.read_bytes()
        check_intro(data, 80)
        assert line(data, 4, 80).startswith("BANK 0 RAM PASS 1/2"), name
        assert line(data, 14, 80) == "", name
        for pass_no in (1, 2):
            page = (build/f"{name}-repeat-pass-{pass_no}.bin").read_bytes()
            check_intro(page, 80)
            assert line(page, 4, 80) == f"BANK 0 RAM PASS {pass_no}/2      PAGE FF"
    return (build/f"{name}.vram").read_bytes()


def run_monitor(name, commands):
    (build/"test.mon").write_text(commands)
    with (build/f"{name}.log").open("w") as log:
        subprocess.run([sys.argv[1], *([] if os.getenv("VICE_GUI_CHECK") else ["-console", "-nativemonitor"]), *sys.argv[2:], "-sounddev", "dummy", "-sound", "-warp",
                        "-initbreak", "reset", "-moncommands", "test.mon",
                        "-exitscreenshot", f"{name}-vdc.png", "-exitscreenshotvicii", f"{name}-vic.png"],
                       cwd=build, stdout=log, stderr=subprocess.STDOUT, timeout=35, check=True)


def line(data, row, width):
    return bytes(c + 64 if c < 32 else c for c in data[row*width:(row+1)*width]).decode().rstrip()

def check_intro(data, width):
    assert line(data, 0, width) == "C128 Z80 DIAGNOSTIC ROM BY YTM/ELYSIUM"
    assert line(data, 1, width) == "STARTS WITHOUT WORKING RAM, CIA OR 8502"
    assert line(data, 2, width) == ""

def screens(name, injection=""):
    vdc = run(name, injection)
    vic = (build/f"{name}.vicram").read_bytes()
    compact = name == "keys" and line(vdc, 1, 80).startswith("PASS 65536")
    first = 0 if compact else 3
    if name in ("normal", "fault"):
        displays = [(vdc, 80)]
        if name == "normal":
            displays.append((vic, 40))
        action = "START" if name == "normal" else "RETRY"
        for data, width in displays:
            check_intro(data, width)
            assert line(data, 5, width) == "CIA1 KEY MATRIX - LIVE ROWS 0-10"
            assert line(data, 7, width) == ""
            assert line(data, 8, width) == f"SPACE: {action} EXTENDED TEST"
    rows = [line(vdc, n, 80) for n in range(first, first+4)]
    if name not in ("fault", "checkerboard"):
        assert rows == [line(vic, n, 40) for n in range(first, first+4)], rows
    if compact:
        assert rows[0] == "C128 Z80 DIAGNOSTIC ROM BY YTM/ELYSIUM"
        assert line(vdc, 4, 80) == "VIDEO STANDARD:  VIC PAL"
    else:
        check_intro(vdc, 80)
        assert rows[0] == "C128 Z80 RAM DIAGNOSTIC  VIC PAL"
    print(name, rows[1], rows[3])
    return rows

def corrupt(at, address, ignores=0):
    resumes = "x\n" * (ignores + 1)
    return f"""break exec ${at}
{resumes}
bank ram
> {address} a5
delete"""

# The VDC monitor bank applies the current R28 address mapping, just like R31.
def symbol(label):
    return re.search(rf"^{label}\s+EQU\s+([0-9A-F]+)H",
                     (build/"expansion.sym").read_text(), re.M)[1]

def dump_assets(prefix):
    return f'''bank vdc
bsave "{prefix}-text.bin" 0 0000 07ff
bsave "{prefix}-attr.bin" 0 0800 0fff
bsave "{prefix}-font.bin" 0 2000 23ff
'''

def keyboard_snapshot(source, target, pressed):
    snapshot = bytearray(source.read_bytes())
    header = snapshot.index(b"KEYBOARD" + bytes(8))
    assert snapshot[header+16:header+22] == bytes.fromhex("01 01 76 00 00 00")
    matrix = [0]*24  # 16 row masks, followed by eight column masks.
    for row, col in pressed:
        matrix[row] |= 1 << col
        matrix[16+col] |= 1 << row
    struct.pack_into("<24I", snapshot, header+22, *matrix)
    target.write_bytes(snapshot)


def check_bitmap_keys():
    # C128 matrix positions in keycap order, 1..8 followed by A..H.
    switches = [(7,0), (7,3), (1,0), (1,3), (2,0), (2,3), (3,0), (3,3),
                (1,2), (3,4), (2,4), (2,2), (1,6), (2,5), (3,2), (3,5)]
    with tempfile.TemporaryDirectory(dir=build) as directory:
        tmp = Path(directory).resolve()
        commands = "cpu z80\n"
        cases = []
        for key, switch in enumerate(switches):
            for shifted in (False, True):
                value = key % 8 + 8*shifted
                pressed = [switch]
                if shifted:
                    pressed.append((1,7) if key % 2 else (6,4))
                vic = (0x10 | value) if key < 8 else value << 4
                vdc = (0xf0 | value) if key < 8 else value << 4
                cases.append((pressed, vic, vdc))
        cases.append(([(4,1)], 0x10, 0xf0))  # I, held over multiple scans
        for n, (pressed, vic, vdc) in enumerate(cases):
            snap = tmp/f"{n}.vsf"
            keyboard_snapshot(build/"bitmap-keys.vsf", snap, pressed)
            # x128 3.8 snapshots omit the Z80 register file. Resume the
            # captured bitmap loop with the same verified bank-0 stack.
            commands += f'undump "{snap}"\ncpu z80\nr pc=${symbol("bitmap_poll")}\nr sp=$3efe\n'
            commands += "bank io\n> d600 18\n> d601 20\n> d600 1a\n> d601 f0\n"
            commands += f"break exec ${symbol('bitmap_poll')}\nx\nx\nx\ndelete\n"
            commands += (f'bank ram\nbsave "{tmp}/{n}.vic" 0 4000 43e7\n'
                         f'bank io\n> d600 1a\nbsave "{tmp}/{n}.vdc" 0 d601 d601\n'
                         f'> d600 18\nbsave "{tmp}/{n}.r24" 0 d601 d601\n')
        run_monitor("matrix-switches", commands + "quit\n")
        for n, (pressed, vic, vdc) in enumerate(cases):
            assert (tmp/f"{n}.vic").read_bytes() == bytes([vic])*1000, pressed
            assert (tmp/f"{n}.vdc").read_bytes() == bytes([vdc]), pressed
            assert (tmp/f"{n}.r24").read_bytes() == bytes([0x60 if pressed == [(4,1)] else 0x20]), pressed

if os.getenv("CHECK_CONFIGS"):
    import itertools
    from PIL import Image

    names = ("BLACK", "DARK GRAY", "BLUE", "LIGHT BLUE", "GREEN", "LIGHT GREEN",
             "CYAN", "LIGHT CYAN", "RED", "LIGHT RED", "MAGENTA", "LIGHT MAGENTA",
             "BROWN", "YELLOW", "LIGHT GRAY", "WHITE")
    palette = ((0,0,0), (85,85,85), (0,0,170), (85,85,255), (0,170,0), (85,255,85),
               (0,170,170), (85,255,255), (170,0,0), (255,85,85), (170,0,170),
               (255,85,255), (170,85,0), (255,255,85), (170,170,170), (255,255,255))
    pairs = (0xf0, 0x0f, 0xe2, 0x1e, 0x2d, 0x3c, 0x4b, 0x5a,
             0x69, 0x78, 0x87, 0x96, 0xa5, 0xb4, 0xc3, 0xd1)

    bitmap_captions = ((168, 28, "AUTO CONTINUE IN 20 S"), (176, 28, " PRESS SPACE FOR RESULTS "),
                       (184, 20, "1-8/A-H+SHIFT:COL I:INV J:FILL0/1 K:COPY"))

    def check_panels(name):
        def panel(label):
            with Image.open(build/f"{name}-{label}_visible.png") as im:
                return im.convert("RGB")

        for pair in pairs:
            fg, bg = palette[pair >> 4], palette[pair & 15]
            im = panel(f"global-{pair:02x}")
            assert set(im.getdata()) == {fg, bg}, (name, pair)
            assert 400 < sum(pixel == fg for pixel in im.getdata()) < 2400, (name, pair)

        bitmap = panel("bitmap").convert("1")
        box = bitmap.getbbox()
        bits = bitmap.crop(box)
        assert bits.size == (640, 200), (name, box)
        # Sample the actual VDC output during generation. The raster can lag
        # the CPU register write by a frame, so compare fully displayed rows.
        last_height = 0
        for suffix in ("early", "late"):
            with Image.open(build/f"{name}-drawing-{suffix}.png") as im:
                partial = im.convert("1")
            bounds = partial.getbbox()
            assert bounds is not None, (name, suffix, "blank screen")
            visible = partial.crop(bounds)
            width, height = visible.size
            assert width == 640 and last_height < height < 200, (name, suffix, bounds)
            assert visible.tobytes() == bits.crop((0, 0, width, height)).tobytes(), (name, suffix)
            last_height = height
        with Image.open(build/f"{name}-restoring.png") as im:
            restored_view = im.convert("1").crop(box)
        assert restored_view.crop((0, 0, 640, 72)).tobytes() == bits.crop((0, 128, 640, 200)).tobytes()
        assert restored_view.crop((0, 72, 640, 200)).getbbox() is None
        expected = bytearray()
        for y in range(200):
            for x in range(80):
                if y % 16 == 0 or y == 199 or x == 79:
                    value = 0xff
                elif x % 8 == 0:
                    value = 0x80
                elif x < 24:
                    value = 0xaa
                elif x < 48:
                    value = 0xff if y % 2 else 0
                else:
                    value = 0xf0 if y & 4 else 0x0f
                expected.append(value)
        glyphs = (build/"boot.bin").read_bytes()[int(sym["glyphs"], 16):]
        for y0, x, caption in bitmap_captions:
            for y in range(8):
                offset = (y0+y)*80+x
                expected[offset:offset+len(caption)] = bytes(
                    glyphs[(ord(c) & 63)*8+y] for c in caption)
        assert bits.tobytes() == expected, name

        bars = panel("attributes").crop(box)
        labels = (build/f"{name}-swatches.bin").read_bytes()
        for i, color in enumerate(palette):
            x, y = i%4*160, i//4*24
            assert bars.crop((x, y, x+160, y+16)).getcolors() == [(160*16, color)]
            pos = (i//4*3 + 2)*80 + 20*(i%4)
            assert line(labels[pos:pos+20], 0, 20) == names[i]
            assert len(bars.crop((x, y+16, x+160, y+24)).getcolors()) == 2

    # Supply sampled CIA1 row 4 keys to the running bitmap. Hold each for
    # two scans. A held J must not toggle back to the previous fill value.
    block_cases = (("fill-ink", 4), ("fill-paper", 4), ("copy", 32), ("inverse-fill", 6))

    def capture_blocks(name):
        commands = ""
        for operation, mask in block_cases:
            for _ in range(2):
                commands += checkpoint("bitmap_matrix_ready") + f"bank ram\n> 3904 {mask:02x}\n"
            commands += settle_panel("bitmap_visible")
            prefix = f"{name}-block-{operation}"
            for ext in ("bin", "png", "r24"):
                (build/f"{prefix}.{ext}").unlink(missing_ok=True)
            commands += (f'bank vdc\nbsave "{prefix}.bin" 0 0000 3e7f\n'
                         f'bank io\n> d600 18\nbsave "{prefix}.r24" 0 d601 d601\n'
                         f'screenshot "{prefix}.png" 2\n')
        return commands

    def check_blocks(name):
        with Image.open(build/f"{name}-bitmap_visible.png") as im:
            pixels = im.convert("1")
            box = pixels.getbbox()
            original = pixels.crop(box).tobytes()
        for operation, _ in block_cases:
            prefix = build/f"{name}-block-{operation}"
            expected = bytearray(original)
            for y in range(64, 128):
                dest = y*80+4
                if operation == "copy":
                    patch = original[dest+48:dest+64]
                else:
                    patch = bytes([0 if operation == "fill-paper" else 255])*16
                expected[dest:dest+16] = patch
            assert prefix.with_suffix(".bin").read_bytes() == expected, (name, operation)
            inverse = operation == "inverse-fill"
            assert prefix.with_suffix(".r24").read_bytes() == bytes([0x60 if inverse else 0x20])
            with Image.open(prefix.with_suffix(".png")) as im:
                rendered = im.convert("1").crop(box).tobytes()
            assert rendered == (bytes(v ^ 255 for v in expected) if inverse else expected), prefix

    def capture_row(prefix, row):
        commands = ""
        for bank, addr, width in (("vdc", 0, 80), ("ram", 0x2000, 40)):
            path = build/f"{prefix}-{bank}.bin"
            path.unlink(missing_ok=True)
            begin = addr + row*width
            commands += f'bank {bank}\nbsave "{path.name}" 0 {begin:04x} {begin+39:04x}\n'
        return commands

    def check_row(prefix, expected):
        for bank in ("ram", "vdc"):
            raw = (build/f"{prefix}-{bank}.bin").read_bytes()
            assert line(raw, 0, 40) == expected, (prefix, bank, raw)

    for banks, size in itertools.product((2, 4), (16, 64)):
        sys.argv.extend(["-c128fullbanks" if banks == 4 else "+c128fullbanks", f"-VDC{size}KB"])
        name = f"ram{banks*64}-vdc{size}"
        low_symbols = (build/"low.sym").read_text()
        low_fill = re.search(r"^low_fill_page\s+EQU\s+([0-9A-F]+)H", low_symbols, re.M)[1]
        capture = border_probe(sym["page_border_written"], name+"-extended")
        capture += border_probe(low_fill, name+"-low")
        capture += f"break exec ${symbol('bank_check_up')}\nx\n"
        capture += capture_row(name+"-march", 13) + "delete\n"
        for prefix, label in (("before","video_test"), ("after","video_finished")):
            for section in ("text","attr","font"):
                (build/f"{prefix}-{section}.bin").unlink(missing_ok=True)
            capture += f"break exec ${symbol(label)}\nx\n" + dump_assets(prefix) + "delete\n"
            if label == "video_test":
                for phase in range(4):
                    capture += f"break exec ${symbol('v_sweep')}\nx\ndelete\n"
                    capture += f"break exec ${symbol('v_byte')}\nx\n"
                    capture += capture_row(f"{name}-vram-{phase}", 9) + "delete\n"
        for label in ("visual_tests", "global_visible", "attributes_visible",
                      "help_visible", "bitmap_visible", "visual_finished"):
            capture += f"break exec ${symbol(label)}\nx\n"
            if label in ("attributes_visible", "help_visible", "bitmap_visible"):
                capture += "delete\n" + settle_panel(label)
            if label in ("visual_tests", "visual_finished"):
                for section in ("text", "attr", "font"):
                    (build/f"{label}-{section}.bin").unlink(missing_ok=True)
                capture += dump_assets(label)
            else:
                for index, pair in enumerate(pairs if label == "global_visible" else [None]):
                    if index:
                        capture += "x\n"
                    prefix = f"{name}-{label}" if pair is None else f"{name}-global-{pair:02x}_visible"
                    panel = build/f"{prefix}.png"
                    panel.unlink(missing_ok=True)
                    capture += f'screenshot "{panel.name}" 2\n'
                    if label != "bitmap_visible":
                        capture += capture_row(prefix, 13)
                    if label != "bitmap_visible":
                        capture += capture_row(prefix+"-title", 12)
                    if label == "help_visible":
                        for row in (6, *range(8, 14), 15):
                            capture += capture_row(f"{name}-help-{row}", row)
                    if label == "attributes_visible":
                        capture += capture_row(name+"-attr-next", 14)
                        for row in (15, 17, 18, 19, 20):
                            capture += capture_row(f"{name}-attribute-blank-{row}", row)
                        path = build/f"{name}-swatches.bin"
                        path.unlink(missing_ok=True)
                        capture += f'bank vdc\nbsave "{path.name}" 0 0000 03bf\n'
            if label == "bitmap_visible" and banks == 2:
                capture += capture_blocks(name)
            if label in ("attributes_visible", "help_visible", "bitmap_visible"):
                capture += advance_panel(label)
            else:
                capture += "delete\n"
            if label == "bitmap_visible":
                path = build/f"{name}-restoring.png"
                path.unlink(missing_ok=True)
                capture += f"break exec ${symbol('assets_page')}\n" + "x\n"*9
                capture += f'screenshot "{path.name}" 2\ndelete\n'
            if label == "help_visible":
                capture += f"break exec ${symbol('bitmap_row')}\nx\nx\n"
                capture += capture_row(name+"-drawing", 12) + "delete\n"
                capture += f"break exec ${symbol('bitmap_progress')}\n"
                for suffix, steps in (("early", 8), ("late", 10)):
                    path = build/f"{name}-drawing-{suffix}.png"
                    path.unlink(missing_ok=True)
                    capture += "x\n"*steps + f'screenshot "{path.name}" 2\n'
                capture += "delete\n"
        capture += f"break exec ${sym['scan_start']}\nx\ndelete\n"
        capture += capture_row(name+"-menu", 14) + capture_row(name+"-quick", 9)
        capture += capture_row(name+"-optional-blank", 12) + capture_row(name+"-menu-keys", 2)
        optional = ""
        for march_pass in range(12):
            optional += checkpoint("vram_heading") + checkpoint("vram_page_shown")
            optional += capture_row(f"{name}-march-vram-{march_pass}", 12)
        marker = build/f"{name}-m-ignored.bin"
        marker.unlink(missing_ok=True)
        optional += checkpoint("march_done") + "bank vdc\n> 1000 a5\n" + press_m()
        optional += (f"break exec ${sym['scan_start']}\nx\ndelete\nbank vdc\n"
                     + f'bsave "{marker.name}" 0 1000 1000\n')
        data = run(name, capture, optional=optional)
        assert marker.read_bytes() == bytes([0xa5]), name
        check_row(name+"-menu", "DONE - SPACE: REPEAT   M: VDC RAM MARCH")
        check_row(name+"-menu-keys", "CIA1 KEY MATRIX - LIVE ROWS 0-10")
        check_row(name+"-quick", f"VDC VRAM {size}K QUICK PASS ({size-5}K TESTED)")
        check_row(name+"-optional-blank", "")
        assert line(data, 12, 80) == "VDC MARCH PASS", line(data, 12, 80)
        check_border(name+"-extended")
        check_border(name+"-low")
        check_panels(name)
        if banks == 2:
            check_blocks(name)
        check_row(name+"-drawing", "DRAWING BOTH BITMAPS - PLEASE WAIT")
        for number, pair in enumerate(pairs, 1):
            check_row(f"{name}-global-{pair:02x}_visible-title",
                      f"VDC COLORS {number:02}/16  5 SEC OR SPACE: NEXT")
            caption = f"TEXT: {names[pair >> 4]:13} BG: {names[pair & 15]}"
            check_row(f"{name}-global-{pair:02x}_visible", caption)
        check_row(f"{name}-attributes_visible-title", "")
        check_row(f"{name}-attributes_visible", "EXPECT 16 LABELED COLOR SWATCHES ON VDC")
        check_row(name+"-attr-next", "PRESS SPACE FOR BITMAP TEST INSTRUCTIONS")
        for row in (15, 17, 18, 19, 20):
            check_row(f"{name}-attribute-blank-{row}", "")
        check_row(f"{name}-help-6", "BITMAP TEST CONTROLS")
        check_row(f"{name}-help-15", "PRESS SPACE TO DRAW BOTH BITMAPS")
        for row, hint in enumerate(("BITMAP: 1-8 BACKGROUND, A-H FOREGROUND",
                                    "INDEX 0-7 OR HOLD EITHER SHIFT FOR 8-15",
                                    "I: INVERT VDC DISPLAY",
                                    "J: FILL LEFT VDC PATCH WITH INK/PAPER",
                                    "K: COPY RIGHT VDC CHECKERBOARD TO LEFT",
                                    "ON BITMAP: SPACE RETURNS TO RESULTS"), 8):
            check_row(f"{name}-help-{row}", hint)
        check_row(name+"-march", "PAGE FF SEED 00 STEP 1/6")
        for phase, pattern in enumerate(("WRITE 00", "CHECK 00", "WRITE FF", "CHECK FF")):
            check_row(f"{name}-vram-{phase}", f"VDC VRAM {size}K {pattern} PAGE 10")
        for n in range(12):
            step = n % 6 + 1
            seed = "00" if n < 6 else "55"
            direction = "UP  " if step <= 3 else "DOWN"
            page = "10" if step <= 3 else ("3F" if size == 16 else "FF")
            check_row(f"{name}-march-vram-{n}",
                      f"VDC VRAM {size}K MARCH {seed} {step}/6 {direction} PAGE {page}")
        vic = (build/f"{name}.vicram").read_bytes()
        for row in range(5, 15):
            assert line(vic, row, 40) == line(data, row, 80), (name, row)
        assert line(data, 11, 80) == "SID: 3 RISING TONES (LISTENING TEST)"
        assert line(data, 14, 80) == "DONE - PRESS SPACE TO REPEAT TESTS"
        for section in ("text", "attr", "font"):
            assert ((build/f"visual_tests-{section}.bin").read_bytes() ==
                    (build/f"visual_finished-{section}.bin").read_bytes()), (name, section)
        assert line(data, 5, 80).startswith(f"BANK PROBE: {banks*64}K"), line(data, 5, 80)
        for bank in range(1, banks):
            assert line(data, 5+bank, 80) == f"BANK {bank} MARCH 00/FF 55/AA PASS"
        assert line(data, 9, 80) == f"VDC VRAM {size}K QUICK PASS ({size-5}K TESTED)", line(data, 9, 80)
        assert line(data, 10, 80).endswith("OK OK OK OK")
        for section in ("text","attr","font"):
            a = (build/f"before-{section}.bin").read_bytes()
            b = (build/f"after-{section}.bin").read_bytes()
            if section == "text":
                a, b = a[:720]+a[800:], b[:720]+b[800:]
            assert a == b, (name,section)
        print(name, "OK")
        del sys.argv[-2:]
    # Press during 01/16 and keep PB4 low. The first panel must take the
    # skip branch and 02/16 must expire normally while Space is still held.
    timer_log = build/"global-color-timing.log"
    timer_log.unlink(missing_ok=True)
    skip = checkpoint("global_poll") + f'logname "{timer_log.name}"\nlog on\nstopwatch reset\n'
    skip += "bank io\n> dc01 ef\n> dc03 10\n"
    skip += checkpoint("global_skipped") + "stopwatch\n" + capture_row("skipped-first", 12)
    skip += checkpoint("global_timeout") + "stopwatch reset\n"
    skip += checkpoint("global_expired") + "stopwatch\nlog off\n" + capture_row("held-second", 12)
    run("vic-bitmap", skip, stop_at="bitmap_visible")
    skipped, automatic = map(int, re.findall(r"Stopwatch:\s+(\d+)", timer_log.read_text()))
    assert skipped < 985248 * 0.02 and 4.9 < automatic / 985248 < 5.1, (skipped, automatic)
    print(f"PAL global color timeout: {automatic / 985248:.3f} s ({automatic} cycles)")
    check_row("skipped-first", "VDC COLORS 01/16  5 SEC OR SPACE: NEXT")
    check_row("held-second", "VDC COLORS 02/16  5 SEC OR SPACE: NEXT")
    with Image.open(build/"vic-bitmap-vic.png") as im:
        # PAL x128 screenshot geometry. The changing border can itself be white.
        assert im.size == (384, 272), im.size
        pixels = im.convert("L").point(lambda v: 255 if v > 230 else 0, mode="1")
        vic_bits = pixels.crop((32, 35, 352, 235))
    with Image.open(build/"vic-bitmap-vdc.png") as im:
        pixels = im.convert("1")
        vdc_bits = pixels.crop(pixels.getbbox()).tobytes()
    assert vic_bits.size == (320, 200), vic_bits.size
    expected = bytearray(vdc_bits[::2])
    expected[39::40] = bytes([255])*200
    for y0, x, caption in bitmap_captions:
        vic_x = x-20
        for y in range(y0, y0+8):
            # The pattern repeats every 16 lines. Both screens use full-width glyphs.
            expected[y*40:(y+1)*40] = expected[(y-16)*40:(y-15)*40]
            expected[y*40+vic_x:y*40+vic_x+len(caption)] = vdc_bits[y*80+x:y*80+x+len(caption)]
    assert vic_bits.tobytes() == expected
    check_bitmap_keys()
    # Snapshots omit VDC raster state. Exercise the same I row mask in a
    # continuous run to compare the two rendered outputs.
    invert = checkpoint("attributes_visible") + advance_panel("attributes_visible")
    invert += checkpoint("help_visible") + advance_panel("help_visible")
    invert += checkpoint("bitmap_visible") + checkpoint("bitmap_matrix_ready")
    invert += "bank ram\n> 3904 02\n"
    run("bitmap-inverse", invert, stop_at="bitmap_poll")
    with Image.open(build/"bitmap-inverse-vdc.png") as im:
        inverse = im.convert("1").crop((112, 39, 752, 239)).tobytes()
    assert inverse == bytes(b ^ 255 for b in vdc_bits)
    with Image.open(build/"bitmap-inverse-vic.png") as im:
        assert im.convert("1").crop((32, 35, 352, 235)).tobytes() == vic_bits.tobytes()
    print("Bitmap keyboard: 32 color selections, both Shift keys and VDC-only inverse OK")
    # Inject errors through monitor physical banks, not via the Z80 aperture.
    sys.argv += ["-c128fullbanks", "-VDC64KB"]
    # Four distinct direct banks, but a bad page-1 read. Change DE after
    # the aperture read and before comparison, leaving direct tags intact.
    for bank, message in ((1, "BANK 1 PAGE MAP FAIL"), (2, "256K - PAGE MAP FAIL 2/3")):
        name = f"bank{bank}-map"
        commands = (f"cpu z80\nbreak exec ${sym['scan_start']}\nx\ndelete\n"
                    + f"r pc=${sym['start_extended']}\n" + checkpoint("detect_banks"))
        for index in range(4):
            commands += f"bank ram{index:02x}\n> 605a {0xa0+index:02x}\n"
        for _ in range(2 if bank == 2 else 1):
            if bank == 2:
                commands += checkpoint("verify_upper_map")
            commands += checkpoint("aperture_sample") + "r de=00ff\n"
        commands += checkpoint("detected")
        for index in range(4):
            dump = build/f"{name}-restore-{index}.bin"
            dump.unlink(missing_ok=True)
            commands += f'bank ram{index:02x}\nbsave "{dump.name}" 0 605a 605a\n'
        commands += checkpoint("peripherals") + capture_row(name, 5)
        commands += capture_row(name+"-bank1", 6) + capture_row(name+"-bank2", 7)
        run_monitor(name, commands + "quit\n")
        for index in range(4):
            assert (build/f"{name}-restore-{index}.bin").read_bytes() == bytes([0xa0+index])
        check_row(name, "BANK PROBE: " + message)
        check_row(name+"-bank1", "" if bank == 1 else "BANK 1 MARCH 00/FF 55/AA PASS")
        check_row(name+"-bank2", "")
    for bank, hits in ((1,0), (3,4)):
        patch = corrupt(symbol("bank_check_up"), "ff02", hits).replace("bank ram", f"bank ram{bank:02x}")
        data = run(f"bank{bank}-fault", patch)
        vic = (build/f"bank{bank}-fault.vicram").read_bytes()
        assert line(vic, 5+bank, 40) == line(data, 5+bank, 80)
        assert "FAIL FF02 00 A5" in line(data, 5+bank, 80), line(data, 5+bank, 80)
    data = run("vram-fault", corrupt(symbol("v_sweep"), "3456", 1).replace("bank ram","bank vdc"))
    assert line((build/"vram-fault.vicram").read_bytes(), 9, 40) == line(data, 9, 80)
    assert "FAIL 3456 62 A5" in line(data, 9, 80), line(data, 9, 80)
    # Corrupt free VRAM between whole March elements on each side of the
    # protected font window, and at the last byte of the 64 KiB device.
    for name, addr, hits, expected in (("up", "1fff", 1, "00"),
                                       ("down", "2400", 3, "00"),
                                       ("final", "ffff", 11, "55")):
        patch = corrupt(symbol("vram_heading"), addr, hits).replace("bank ram", "bank vdc")
        test = f"vram-{name}-fault"
        data = run(test, optional=patch)
        message = f"VDC MARCH FAIL {addr.upper()} {expected} A5"
        assert line(data, 12, 80) == message, line(data, 12, 80)
        assert line((build/f"{test}.vicram").read_bytes(), 12, 40) == message
    print("Physical bank 1, bank 3 and VRAM fault injection OK")
    sys.exit(0)

# Read the title on the VDC before the first destructive RAM pass.
for standard in ("PAL", "NTSC", "UNKNOWN"):
    sys.argv.append("-ntsc" if standard == "NTSC" else "-pal")
    sample = build/f"powerup-{standard}.bin"
    sample.unlink(missing_ok=True)
    commands = f'cpu z80\nbank ram\nbsave "{sample.name}" 0 4000 4fff\nbank cpu\n'
    if standard == "UNKNOWN":
        # Exhaust the bounded scan before it can observe a raster transition.
        commands += f"break exec ${sym['raster_scan']}\nx\ndelete\nr de=1\n"
    path = build/f"title-{standard}.bin"
    path.unlink(missing_ok=True)
    commands += (f"break exec ${sym['test_ram']}\nx\nbank vdc\n"
                 + f'bsave "{path.name}" 0 0000 01df\nquit\n')
    run_monitor(f"title-{standard}", commands)
    assert len(set(sample.read_bytes())) > 128, "Expected randomized main RAM at power-up"
    assert line(path.read_bytes(), 3, 80) == f"C128 Z80 RAM DIAGNOSTIC  VIC {standard}"
    check_intro(path.read_bytes(), 80)
    sys.argv.pop()

# Poison all four color RAM pages just before text is installed, both on
# cold start and when bank 0 finishes its extended March passes.
commands = "cpu z80\n"
for stage, ready in (("startup", "partial"), ("extended", "probe_editor")):
    if stage == "extended":
        commands += f"break exec ${sym['scan_start']}\nx\ndelete\nr pc=${sym['start_extended']}\n"
    commands += (f"break exec ${sym['install_vic_font']}\nx\ndelete\nbank io\nf d800 dbff 06\n"
                 + f'bsave "{stage}-color-before.bin" 0 d800 dbff\n'
                 + f"break exec ${sym[ready]}\nx\ndelete\nbank io\n"
                 + f'bsave "{stage}-color-after.bin" 0 d800 dbff\n')
    for side in ("before", "after"):
        (build/f"{stage}-color-{side}.bin").unlink(missing_ok=True)
run_monitor("vic-text-color", commands + "quit\n")
for stage in ("startup", "extended"):
    for side, expected in (("before", 6), ("after", 1)):
        colors = (build/f"{stage}-color-{side}.bin").read_bytes()
        assert len(colors) == 1024 and all((c & 15) == expected for c in colors), (stage, side)

(build/"page.bin").unlink(missing_ok=True)
(build/"idle.vsf").unlink(missing_ok=True)
idle = screens("normal")
assert idle[1] in ("PASS 65536 BYTES  BANK 0", "PASS 61435 BYTES  BANK 0 STARTUP TEST")
assert idle[1].startswith("PASS 61435"), idle
assert (build/"page.bin").read_bytes() == b"11"
check_border("normal")
assert idle[3].split() == ["00"] * 11

broken = screens("fault", corrupt(sym["up_cell"], "3456"))
assert "3456 00 A5" in broken[1], broken
# Feed real emulated matrix switches via the VICE keyboard snapshot module.
keyboard_snapshot(build/"idle.vsf", build/"pressed.vsf", [(7,4), (8,7)])
pressed = screens("keys")
assert pressed[1].startswith("PASS "), pressed
if not os.getenv("VICE_GUI_CHECK"):
    assert pressed[3].split() == ["00"] * 7 + ["10","80","00","00"], pressed
else:
    assert pressed[1].startswith("PASS 65536") or "EXTENDED" in pressed[1], pressed
rows = screens("checkerboard", corrupt(sym["march_up"], "3456", 2))
assert "3456 55 A5" in rows[1], rows

if os.getenv("REQUIRE_FULL"):
    assert pressed[1].startswith("PASS 65536"), pressed
if pressed[1].startswith("PASS 65536"):
    low_symbols = (build/"low.sym").read_text()
    at = re.search(r"^low_up\s+EQU\s+([0-9A-F]+)H", low_symbols, re.M)[1]
    for name, address, ignores in (("under_boot","0123",0), ("common","0812",0), ("under_mmu","ff02",4)):
        rows = screens(name, corrupt(at,address,ignores))
        assert address.upper() + " 00 A5" in rows[1], rows

# Diagnostic implementation and test details

## How the bank 0 test works

During startup and the bank 0 tests, SP points to a list of operations and arguments in ROM. `RET` fetches the next address and `POP` fetches an argument. This stage performs no stack writes or `CALL` instructions, keeps interrupts disabled, and executes directly from ROM. At startup the Z280 receives CCR `$60` so verification reads reach the bus. Each address range goes through March C−. For the zero seed, the sequence writes zeros, makes two ascending read/write passes with complementary values, makes two corresponding descending passes, and finishes by reading back zeros. The main range and the regions exposed by the MMU are tested separately. The C128 implementation follows the technique described by David Giller. [ROM sequencing technique](https://github.com/misterblack1/trs80-diagnosticrom/blob/82f372b/spt.md) · [Original March test](https://github.com/misterblack1/trs80-diagnosticrom/blob/82f372b/inc/memtestmarch.asm)

The reset segment occupies the 4 KiB Z80 boot window. It contains the register-only RAM test, glyphs, video register tables and a comparison copy of the `$CF19` routine. The 135-byte low-memory test executes at `$CF19`; the extended diagnostics execute at `$E400`. `image.py` places these segments into an otherwise `$FF`-filled 16 KiB region. The 32 KiB image prefixes that region with 16 KiB of `$FF`; the 64 KiB image contains two identical 32 KiB halves. No system KERNAL or BASIC instructions are included.

1. With CR = `$3F`, the boot ROM tests 61,435 bytes of bank 0.
2. After Space and both extended March tests, the Z80 sets CR = `$00` and compares every byte of the routine visible at `$CF19` with the boot ROM copy. It enters the diagnostic region at `$C000–$CFFF` only after a match.
3. The extension sets CR = `$40`. Selecting bank 1 exposes the bottom of the Z80 address space, while the lower 4 KiB of common RAM still maps to physical **bank 0**. Execution stays in the upper ROM while the routine tests `$0000–$0FFF`.
4. A further pass relocates page 1 to physical page `$FF`. CPU addresses `$0100–$0104` now reach the RAM under `$FF00–$FF04`. The program restores page 1 and reports the physical address of any fault it detects.

The full sequence was verified in local x128 3.8 r44935. The emulator monitor altered physical RAM bytes after the Z80 wrote them. The ROM detected faults at `$3456`, `$0123`, `$0812`, and `$FF02` and reported them on the VDC. The keyboard test sets Space and a keypad key in the emulator's keyboard matrix and checks the values displayed by the ROM. Compare emulator results with the physical board under test.

## Additional tests after Space

Once all of **bank 0** passes, the Z80 executes `expansion.asm` at `$E400`. It uses a stack below `$3F00` and a buffer in verified bank 0 RAM. Both displays show the same progress and results in 40 columns. If an additional bank fails, its first error stays on screen and testing continues with the next device.

| Display row | What it tests |
|---|---|
| BANK PROBE | A direct probe at `$605A` uses CR `$02/$42/$82/$C2` to expose RAM under BASIC low in banks 0–3. It first establishes independence of banks 0 and 1, then writes four distinct tags and repeats with their complements. A separate page-1 aperture read must agree with the direct tags before March uses that aperture. Both CR and P1H select the candidate bank. Original bytes are restored before any bank test. `128K - 2/3 MIRROR 0/1` means direct aliasing; `256K - PAGE MAP FAIL 2/3` means four direct banks were found but the upper aperture failed, so only bank 1 proceeds. `BANK 1 PAGE MAP FAIL` skips all additional bank tests. |
| BANK 1/2/3 | On both displays, `PAGE FF SEED 00 STEP 1/6` gives the page, initial pattern, and March step. Each confirmed bank goes through two March C− sequences (`00/FF` and `55/AA`) across all 65,536 bytes. P1H/P1L map the page into the Z80 window at `$0100–$01FF`, including physical RAM beneath I/O, ROM, and the MMU. In `FAIL FF02 00 A5`, the address belongs to the bank named at the start of the row, followed by the expected and observed bytes. |
| VDC VRAM | `VDC VRAM DETECTING SIZE` appears first, followed by progress such as `VDC VRAM 64K CHECK FF PAGE A6`. WRITE and CHECK identify the write and verification phases. 00 and FF select the address-dependent pattern and its complement. PAGE is the high byte of the VRAM address. The ROM selects 64 KiB addressing in R28 and probes for aliasing between `$1F00` and `$9F00` using two complementary pairs of tags. It restores the probe bytes, writes and verifies the address-dependent pattern in free VRAM, then repeats with its complement. The normal run then continues to the peripheral and visual tests. The ranges are `$1000–$1FFF` and `$2400` to the end of detected memory, covering **11 KiB** on a 16 KiB VDC or **59 KiB** on a 64 KiB VDC. |
| CIA1 A/B, CIA2 A/B | Four separate results. Each timer runs in one-shot mode from the Φ2 clock. The test checks that the timer starts, stops, and sets its own underflow bit in the ICR. It runs without a diagnostic harness or enabling IRQ/NMI. |
| SID | Listen for three ascending tones from voices 1, 2, and 3 in order. Automated tests use the `dummy` audio backend and require no physical audio device. |

### Optional March C− in VDC memory

The address-pattern check is a quick first pass that retains sensitivity to addressing errors. It writes a whole pattern before verifying it. March C− also checks a cell immediately before changing it, then revisits cells in both address orders. This can expose transition faults and faults where changing one cell disturbs another.

Each seed (`00`, then `55`) gets six sweeps across **all free VRAM**, skipping the live display and glyphs. With `x` as the seed and `~x` its complement, the sweeps are:

| Step | Direction | Accesses to each byte, in order |
|---|---|---|
| 1 | Up | Write x |
| 2 | Up | Read x, write ~x |
| 3 | Up | Read ~x, write x |
| 4 | Down | Read x, write ~x |
| 5 | Down | Read ~x, write x |
| 6 | Down | Read x |

The VDC advances its VRAM pointer after each R31 access. The Z80 sets R18/R19 back to the same address before the paired write and explicitly selects each address on the descending sweeps. Both displays show progress, for example `VDC VRAM 64K MARCH 55 4/6 DOWN PAGE FF`. A mismatch reports the VRAM address, expected byte, and observed byte. The quick-test result gives both installed and tested memory, for example `VDC VRAM 64K QUICK PASS (59K TESTED)`. PASS requires verification of both address patterns. The separate VDC MARCH PASS requires all six steps for both seeds. In stock x128 PAL, the March portion alone took about 73 seconds for 11 KiB tested and 6 minutes 30 seconds for 59 KiB tested, measured in emulated cycles. Timing on a physical Z280 can differ.

On 2026-12-01, hardware with an older VDC revision and upgraded VRAM reported a March failure at `$401A`. The expected/observed bytes and March step are needed to diagnose it. The size probe distinguishes `$1F00` from `$9F00` with opposite tags in two polarities, so it checks independence across `$8000`; it does not independently qualify every address line or long-term retention. The quick test and March provide the wider checks. The code sets R28 bit 4 before the size probe, keeps it set for detected 64 KiB, and restores the original R28 on a 16 KiB or inconclusive result. R28 is preserved through the visual tests and the optional March. Existing Kernal64 and Z64K screenshots show March PASS for 64 KiB, from an earlier ROM build; this does not establish hardware behavior for a particular VDC revision.

The main RAM probe selects banks directly through CR and verifies the relocated aperture separately. Correct page-1 mapping on dual-MMU hardware requires matching P0L/P1L page numbers in both MMUs.


## VDC and VIC display patterns

At reset the VDC uses **global text colors**. R26 = `$F0` gives white text on black. Bit 6 of R25 is clear, disabling per-cell attributes. After the SID tones at the end of the extended stage, the visual tests begin.

| Pattern | Expected display |
|---|---|
| VDC GLOBAL COLORS | The heading counts from `01/16` to `16/16`. Each screen advances automatically after about five seconds. Press **Space** to skip to the next one immediately. Each RGBI color appears once as foreground and once as background. Both displays name the expected colors in the `TEXT` and `BG` fields. |
| VDC ATTRIBUTES | Sixteen RGBI swatches in four rows of four. Each has its English color name directly below it in white text on black. The first swatch (`BLACK`) blends into the background. With bit 6 of R25 set, the VDC uses cell attributes to color each swatch. Below the swatches, the first caption describes the expected VDC output. The second prompts you to press **Space** for the bitmap test instructions. |
| VDC 640×200 and VIC 320×200 bitmaps | A white grid with three fields, from left to right: one-pixel vertical stripes, horizontal stripes, and a 4×4-pixel checkerboard. The ROM draws directly into VDC VRAM at `$0000–$3E7F`. After `DRAWING BOTH BITMAPS - PLEASE WAIT`, the VDC reveals the pattern from the top as each group of eight scanlines is ready. The VIC keeps the message visible while drawing, then shows the same three fields at its own resolution. Its bitmap occupies bank 0 RAM at `$6000–$7F3F`, with the color matrix at `$4000`. Both completed bitmaps show `PRESS SPACE FOR RESULTS` with a one-line reminder of the color, inverse, fill, and copy keys immediately below. Space or the 20-second countdown returns to results. |

After the attribute test, both displays show a separate **BITMAP TEST CONTROLS** screen. Release Space and press it again at **PRESS SPACE TO DRAW BOTH BITMAPS** to begin drawing immediately, or wait for the countdown. On the finished bitmap, the keys have these effects.

| Key | VDC | VIC |
|---|---|---|
| `1`–`8` | Select background index 0–7. Either Shift key selects 8–15. | Apply the same numeric index to the background of every bitmap cell. |
| `A`–`H` | Select foreground index 0–7. Either Shift key selects 8–15. | Apply the same numeric index to the foreground of every bitmap cell. |
| `I` | Toggle hardware inverse video (R24 bit 6) once per press. | Keep the current colors and bit pattern. |
| `J` | Hardware block fill. The first press draws a solid foreground rectangle in the left stripe field. Further presses alternate background and foreground. | Keep the original bitmap for comparison. |
| `K` | Hardware block copy. The left rectangle becomes a duplicate of the checkerboard patch on the right, including its grid lines. | Keep the original bitmap for comparison. |
| Space | Return to the text results. | Return to the text results. |

For example, **Shift+1** selects background index 8 and **Shift+H** selects foreground index 15. Each chip uses its native palette for the selected index, so the two displays can show different colors. Both start white on black (VDC foreground 15, VIC foreground 1). The text results return in their original colors. The Commodore register reference calls R24 bit 6 “Reverse Screen.” [Commodore 128 Programmer’s Reference Guide](https://www.pagetable.com/docs/Commodore%20128%20Programmer%27s%20Reference%20Guide.pdf)

To check the block engine visually, press **J, J, K**. Look for a solid foreground patch, a solid background patch, then the checkerboard in the same place. The patch measures 128×64 pixels and starts at (32, 64). The copy source starts at (416, 64). You can repeat the sequence with either VRAM size and with inverse video on. For each scanline the ROM sets the destination in R18/R19. A fill seeds the first byte via R31 and fills the remaining 15. A copy sets the source in R32/R33 and copies all 16 bytes. Writing the count to R30 starts the selected operation. The ROM waits for READY and preserves the other R24 settings. These are visual tests on the physical machine.

CIA1 timer A times each global color screen from the C128 Φ2 clock (about 4.99 s on PAL or 4.81 s on NTSC). The ROM polls Space throughout the interval. Holding Space counts as one press. Release it before advancing another panel or restarting from the results. While the results are being restored, the VDC keeps part of its pattern visible and the VIC retains the full bitmap. Both then return to text. At **DONE - SPACE: REPEAT   M: VDC RAM MARCH**, press **Space** to repeat the extended diagnostics immediately, or **M** to run March C− on the detected VDC memory. If the size probe failed, only Space is available. March shows its progress and result on a separate row on both displays. After either PASS or FAIL, Space or the 20-second countdown restarts the diagnostics. During the visual tests the ROM saves the screen and attributes (`$0000–$0FFF` in VRAM) and all 64 glyphs (`$2000–$23FF` in VRAM) in verified bank 0 RAM. On hardware, inspect the patterns visually. The `VDC VRAM … PASS` result refers to the earlier memory write/read test.

## Sources and verification

In addition to its DRAM March test, misterblack1's diagnostic tests VRAM. Depending on the TRS-80 model it distinguishes 7-bit and 8-bit VRAM, determines DRAM capacity, repeats bank tests, displays a video pattern, and signals results with sound or the drive LED. It can signal which bits failed even when the display is unusable. The Model II version relocates code to previously verified RAM to expose RAM beneath ROM. Hardware and test coverage vary by model. The C128 uses its own memory mapping and tests free VRAM while preserving the display. [TRS-80 tests by model](https://github.com/misterblack1/trs80-diagnosticrom/blob/82f372b/README.md#what-the-rom-does)

The Commodore diagnostic instructions inspired the separate CIA timer checks and the SID listening test, both implemented here in Z80 code. The original kit also checks the serial, user, and cassette ports with loopback hardware. This ROM does not report PASS for those connections. [C128 diagnostic kit instruction and troubleshooting manual](https://hd.retrorewind.ca/_media/commodore/c128/c128_diagnostic_instruction_and_troubleshooting_manual.pdf)

The original C128 diagnostic cartridges and their harnesses are collected at [World of Jani](https://blog.worldofjani.com/?p=164). Inspection of the downloaded 588121, 785260 and 789010 ROMs shows that they use main RAM for zero-page variables, screen storage and the 8502's `JSR`/`RTS` stack; 588121 also copies a test routine to `$1000` and executes it there. They can diagnose partially faulty RAM, but require some working RAM to run and report results. DCR Integral Diag 1.0 tests the stack page without using the stack, but its error-reporting path writes to screen RAM and calls a subroutine; its `$A300` entry also uses RAM variables and copies data into RAM. These images therefore do not provide reliable diagnostics with main RAM entirely absent. Jani recommends C64 Dead Test for a C128 with a blank screen, then C128 diagnostics to check upper memory once the C64 side works. This firmware's initial Z80 test and VDC error report instead keep their state in registers and ROM, requiring no working main RAM or 8502; the VDC and its separate VRAM must still work. These cartridge observations come from code inspection, not a physical test with RAM removed.

Tests in x128 3.8 covered all four combinations of 128/256 KiB RAM and 16/64 KiB VRAM. `make check-configs` compares glyphs, screen contents, and attributes before and after the VRAM test, excluding the result row. It also injects faults into physical RAM at `$FF02` in banks 1 and 3 and into VRAM at `$3456` during the address-pattern check. The harness selects M through CIA1, checks that a second M leaves the completed March result in place, and restarts with Space from the normal menu and both March outcomes. The March fault injections cover an ascending pass at `$1FFF`, a descending read/write pass at `$2400`, and final verification of the second seed at `$FFFF`.

The visual tests save screenshots to `build/*_visible.png`. Using Pillow, they check colors and compare the pixels of both bitmaps. They also check the VDC output at two points during drawing and while the results screen is being restored. The VIC bitmap screenshot is saved to `build/vic-bitmap-vic.png`. The monitor checks the pattern captions, March progress, the four address-pattern phases and all twelve VRAM March sweeps, and the completion message on both displays. After the last pattern it verifies byte-for-byte restoration of screen contents, attributes, and glyphs. It also exercises all 32 bitmap color selections through the emulated keyboard matrix, checks the VDC color register and all 1,000 VIC color cells, and compares both rendered bitmaps when VDC inverse is active.

Alternative-emulator observations and the reproducible baseline are described in [emulator validation](emulator-validation.md).

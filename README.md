# C128 Z80 Diagnostic ROM

A diagnostic firmware for the Commodore 128, written for the Z80 that runs first after reset. **It can diagnose a C128 that cannot boot BASIC, even with faulty main RAM, an unavailable keyboard/CIA, a non-working 8502 or bad original system ROMs.** The first RAM test keeps its state in CPU registers and ROM. After RAM passes, the firmware uses it for more detailed diagnostics on both displays.

A C128 needs a substantial part of its hardware to work before the normal BASIC screen appears. This ROM reduces that startup path. It helps expose common RAM faults and provides a useful comparison when investigating the 8502 or the original system ROMs. If this diagnostic completes while normal firmware cannot boot, much of the machine's Z80, memory and display path has been exercised successfully. Further checks can then focus on the original ROMs, the 8502 and the circuitry specific to its operation.

The original C128 diagnostic ROMs available at [World of Jani](https://blog.worldofjani.com/?p=164) need some working main RAM and cannot provide reliable diagnostics when it is entirely absent. If this firmware passes the extended tests and the 8502 works, you can continue testing with those diagnostic ROMs and their matching harness for broader peripheral and port coverage.

**The computer still needs a working Z80, diagnostic ROM access, MMU, PLA, clocks and bus/glue logic. The current startup path also needs a responsive VDC and its own VRAM.** The VIC supplies the border indicator and, after main RAM passes, the 40-column text display. A faulty CIA can prevent keyboard input or correct VIC bank selection; the VDC and automatic progression provide another way to follow the tests. A reported RAM mismatch can originate in the RAM, address/data paths or their decoding. A successful diagnostic does not uniquely distinguish an 8502 fault from a fault in its surrounding circuitry.

**RAM tests overwrite the memory they test.** This is replacement diagnostic firmware. Normal BASIC operation resumes after reinstalling the normal system ROM.

## Connecting the 80-column display with a simple composite adapter

You can view the VDC's 80-column output on a monitor or TV with a composite video input using just two wires from the C128's **RGBI** port. No active converter is needed for this **monochrome** connection. Use a male DE-9 plug and an RCA socket wired as follows:

| C128 RGBI pin | RCA composite connection |
|---|---|
| **1 — Ground** | Outer shell / cable shield |
| **7 — Monochrome video** | Center contact |

Connect the RCA socket to the display's composite video input with a standard video cable. Check the connector's pin numbers before soldering: the solder-side view is mirrored relative to the mating face. The [Commodore 128 System Guide, Appendix C](https://commodore.ca/manuals/128_system_guide/app-c.htm) lists the RGBI connector pinout.

The photo below shows one way to fit the RCA socket into a DE-9 connector hood. This connection lets you follow the VDC diagnostics before main RAM passes, but it cannot show the colors needed to assess the VDC color tests; those require an RGBI display or a suitable color converter.

<img src="docs/images/c128mono.jpg" width="600" alt="Simple C128 RGBI to monochrome composite adapter with an RCA socket fitted into a DE-9 connector hood">

## What the screens show

Screenshots are displayed at native resolution. Scroll the tables horizontally on narrower screens.

These are emulator screenshots of this standalone firmware. The failure examples use deliberate fault injection. They illustrate the messages and display limitations; actual hardware faults can produce different patterns.

### Healthy startup

After a short border blink, the VDC shows the startup RAM test. The expected first result is `PASS 61435 BYTES BANK 0 STARTUP TEST`. The VIC becomes a reliable text display after this pass, when the Z80 installs its glyphs in verified RAM and sets color RAM to white.

| VDC, 80 columns | VIC, 40 columns |
|---|---|
| <table><tr><td><img src="docs/images/startup-vdc.png" width="856" height="288" alt="VDC startup RAM pass and keyboard monitor"></td></tr></table> | <table><tr><td><img src="docs/images/startup-vic.png" width="384" height="272" alt="VIC startup RAM pass and keyboard monitor"></td></tr></table> |

### Healthy extended results

The extended phase checks all 65,536 bytes of bank 0, including RAM hidden by ROM and MMU registers. It then tests independently detected extra banks, VDC RAM, CIA timers and the SID audio path. The pictured machine has 256 KiB main RAM and 64 KiB VRAM. This capture also includes a completed optional VDC March test; the walkthrough below shows the menu before that test. A stock 128 KiB machine reports banks 2/3 as mirrors of 0/1 and tests bank 1.

| VDC | VIC |
|---|---|
| <table><tr><td><img src="docs/images/results-vdc.png" width="856" height="288" alt="VDC extended results on a healthy 256 KiB machine"></td></tr></table> | <table><tr><td><img src="docs/images/results-vic.png" width="384" height="272" alt="VIC extended results on a healthy 256 KiB machine"></td></tr></table> |

### Main RAM failure during startup

`FAIL 3456 00 A5` means address `$3456` returned `$A5` when `$00` was expected. Before main RAM passes, use the VDC for the result. The VIC screen and glyph storage are part of the RAM under test, so its image may be blank, corrupted or changing. Its border still indicates activity when that path works.

| VDC, error report | VIC, unreliable before RAM passes |
|---|---|
| <table><tr><td><img src="docs/images/ram-fail-vdc.png" width="856" height="288" alt="VDC reports a deliberate RAM mismatch at 3456"></td></tr></table> | <table><tr><td><img src="docs/images/ram-fail-vic.png" width="384" height="272" alt="Unreliable VIC display during a deliberately injected startup RAM failure"></td></tr></table> |

### Additional-bank failure after bank 0 passes

Here bank 0 is usable and both displays can report the same error. `BANK 1 ... FAIL FF02 00 A5` refers to physical address `$FF02` in bank 1. Testing continues with the remaining devices.

| VDC | VIC |
|---|---|
| <table><tr><td><img src="docs/images/bank-fail-vdc.png" width="856" height="288" alt="VDC reports the same injected bank 1 fault"></td></tr></table> | <table><tr><td><img src="docs/images/bank-fail-vic.png" width="384" height="272" alt="VIC reports an injected bank 1 fault"></td></tr></table> |

### VDC RAM failure

VRAM is a separate memory from the C128's main RAM. Its quick test and optional March test report VRAM addresses. The displayed screen, attributes and glyph ranges are protected, allowing the error to remain readable. Both screenshots below show `VDC VRAM FAIL 3456 62 A5`: the quick test expected `$62` at VRAM address `$3456` and read the deliberately injected `$A5`.

| VDC | VIC |
|---|---|
| <table><tr><td><img src="docs/images/vram-fail-vdc.png" width="856" height="288" alt="VDC VRAM FAIL 3456 62 A5 on the VDC display"></td></tr></table> | <table><tr><td><img src="docs/images/vram-fail-vic.png" width="384" height="272" alt="VDC VRAM FAIL 3456 62 A5 mirrored on the VIC display"></td></tr></table> |

## Following a normal test run

These additional captures show successive stages on the emulated 256 KiB C128 with 64 KiB VRAM.

### Main RAM test in progress

After bank 0 passes, both displays can show progress while the firmware tests additional banks. Here bank 1 is being verified with seed `$00`, step `2/6`. The page and step fields change as March progresses. A completed bank receives its own PASS or first-error report.

| VDC | VIC |
|---|---|
| <table><tr><td><img src="docs/images/memory-progress-vdc.png" width="856" height="288" alt="VDC shows bank 1 March progress"></td></tr></table> | <table><tr><td><img src="docs/images/memory-progress-vic.png" width="384" height="272" alt="VIC mirrors bank 1 March progress"></td></tr></table> |

### CIA keyboard input

The eleven hexadecimal values are live keyboard-matrix masks. A set bit indicates a pressed key. In this example, emulated **A** and **1** are held: the second value becomes `$04` and the eighth becomes `$01`, producing `00 04 00 00 00 00 00 01 00 00 00`. Releasing the keys returns those values to `$00`. Space uses bit `$10` in the eighth value and starts the extended test. The separate CIA timer checks appear later in the results.

| VDC | VIC |
|---|---|
| <table><tr><td><img src="docs/images/keyboard-active-vdc.png" width="856" height="288" alt="VDC keyboard masks with A and 1 held"></td></tr></table> | <table><tr><td><img src="docs/images/keyboard-active-vic.png" width="384" height="272" alt="VIC keyboard masks with A and 1 held"></td></tr></table> |

### A global VDC color pair

Panel **03/16** should show **light gray text on a blue VDC background**. Its caption names the expected foreground and background. Global-color panels advance after about five seconds; Space advances immediately. The VIC mirrors the instructions in its normal text colors.

| VDC | VIC |
|---|---|
| <table><tr><td><img src="docs/images/color-pair-vdc.png" width="856" height="288" alt="VDC panel 03 light gray text on blue"></td></tr></table> | <table><tr><td><img src="docs/images/color-pair-vic.png" width="384" height="272" alt="VIC instructions for the VDC global color panel"></td></tr></table> |

### VDC attribute colors

The VDC should show sixteen labeled color swatches, four per row. The black swatch blends into the background. Each label names the color to expect. This exercises per-cell attributes; the VIC displays the accompanying instructions. Space or the countdown advances to the bitmap instructions.

| VDC | VIC |
|---|---|
| <table><tr><td><img src="docs/images/attributes-vdc.png" width="856" height="288" alt="VDC sixteen labeled attribute color swatches"></td></tr></table> | <table><tr><td><img src="docs/images/attributes-vic.png" width="384" height="272" alt="VIC instructions for the VDC attribute test"></td></tr></table> |

### VIC and VDC bitmaps

Both displays show a grid with vertical stripes, horizontal stripes and a checkerboard. Their native resolutions differ: **640×200 on VDC** and **320×200 on VIC**. The bottom lines show the countdown and key reminders. Use the color keys, VDC inverse, fill and copy controls described below, or press Space to return to the results.

| VDC | VIC |
|---|---|
| <table><tr><td><img src="docs/images/bitmap-vdc.png" width="856" height="288" alt="VDC bitmap with stripes checkerboard and controls"></td></tr></table> | <table><tr><td><img src="docs/images/bitmap-vic.png" width="384" height="272" alt="VIC bitmap with stripes checkerboard and controls"></td></tr></table> |

### Final results before restart or VDC March

This is the completed normal sequence, **before the optional VDC March test**. The screen reports main RAM, the quick VRAM test, CIA timers and the SID tone sequence. **Space** repeats the extended diagnostics; **M** starts VDC March. The 20-second countdown automatically repeats the diagnostics when no key is pressed. After March, its PASS or FAIL appears on the results screen.

| VDC | VIC |
|---|---|
| <table><tr><td><img src="docs/images/final-menu-vdc.png" width="856" height="288" alt="VDC final results with Space and M choices before March"></td></tr></table> | <table><tr><td><img src="docs/images/final-menu-vic.png" width="384" height="272" alt="VIC final results with Space and M choices before March"></td></tr></table> |

## Images and ROM sockets

Download ready-to-flash images and checksums from the [latest release](https://github.com/ytmytm/c128-z80-rom-diagnostic/releases/latest).

Run `make` to generate these files in the repository root. Choose the image for your motherboard and programmable device.

| Machine | Socket | Image | Layout |
|---|---|---|---|
| C128, C128D with the original board | **U35** | `C128-U35-Z80-DIAGNOSTIC-16K.bin` | 16 KiB diagnostic region |
| C128DCR | **U32** | `C128DCR-U32-Z80-DIAGNOSTIC-32K.bin` | 16 KiB `$FF`, followed by the diagnostic region |
| C128DCR with a compatible 64 KiB device/adapter | **U32**, the same socket as the 32 KiB image | `C128DCR-U32-Z80-DIAGNOSTIC-64K.bin` | Two identical copies of the 32 KiB image |

The 64 KiB image works with either half selected. The former C64 firmware area and every other unused byte are filled with EPROM-friendly `$FF`. Building these images requires no original KERNAL, BASIC or private reference ROM file. The firmware remains on the Z80 throughout the tests.

The 16 KiB region contains the Z80 boot window at file offset `$1000`, a short low-memory test at `$0F19`, and the extended diagnostics at `$2400`. Those correspond to C128 addresses `$D000`/Z80 `$0000`, `$CF19`, and `$E400`. `make check-images` checks the layouts, duplicate halves and all padding bytes.

## Build

Requirements for firmware builds are GNU Make 4.3+, Python 3 and curl. The build uses Pasmo from PATH or an explicit `PASMO=/path/to/pasmo`. Otherwise it installs Pasmo 0.5.3 under `tools/`, trying the verified x86-64 Linux package first and compiling the verified source archive when needed. The source fallback requires a native C++ compiler, tar and make.

```sh
make
make check-images
make help
```

```sh
make clean
```

`clean` removes generated images and `build/`, including test captures. Downloaded tools are cached in `tools/`. All sources and build scripts needed by this project are inside this repository.

## Run and test in VICE

An installed compatible `x128` can be selected with `X128=/path/to/x128`. For the reproducible baseline, build unmodified VICE 3.8 locally:

```sh
# Debian/Ubuntu dependencies for the emulator and automated tests
sudo apt-get install build-essential curl flex bison dos2unix xa65 pkg-config gettext texinfo \
  libgtk-3-dev libglew-dev libcurl4-openssl-dev libpng-dev zlib1g-dev xvfb xauth python3-pil
make tools-vice
make vice
```

`make vice` opens VIC and VDC. The emulator receives generated `$FF` placeholders for its unused ROM slots, so a separate Commodore ROM set is unnecessary. Automated tests select the dummy sound backend. The pinned test build omits ALSA/PulseAudio; use an audio-enabled installed VICE or the physical machine for the SID listening test.

```sh
# With a desktop display
make check-full check-countdowns check-configs

# Headless Linux, including CI
xvfb-run -a make check-full check-countdowns check-configs
```

The source archive is pinned and checksum-verified. Tests start with randomized main RAM. [Emulator validation and compatibility](docs/emulator-validation.md) documents the baseline and older-emulator limitations. The included GitHub Actions workflow is configured for x86-64 and ARM64 Linux, runs the test suite under Xvfb, and uploads the three images plus test evidence. Local validation during extraction used x86-64 Linux. See the [Actions runs](https://github.com/ytmytm/c128-z80-rom-diagnostic/actions) for hosted validation of each revision.

`make kernal64` and `make z64k` download the alternative emulators into `tools/`; Java 11+ is required. Their earlier validation is documented separately from the VICE baseline.

## Test sequence and controls

- Startup tests 61,435 main-RAM bytes using register-only March C−, then displays the keyboard matrix and an extended-test prompt.
- Space starts the extended phase immediately. A software countdown automatically takes the same action after approximately 20 seconds, allowing progress without keyboard input or working CIA timers.
- The extended phase uses both `00/FF` and `55/AA` March patterns, tests hidden bank-0 RAM, probes extra banks independently, then tests those banks through a checked page-1 aperture.
- The VDC size probe uses actual writes and reads. It selects 64 KiB geometry in R28 before probing, preserves that setting after detecting 64 KiB, and performs a quick address-pattern test in free VRAM.
- Global VDC color panels advance after about five seconds. Space advances immediately. Attribute and bitmap-instruction panels have 20-second countdowns.
- On the bitmap, `1–8` select background colors, `A–H` select foreground colors, and Shift selects the other eight entries. `I` toggles VDC inverse, `J` toggles hardware fill, and `K` performs hardware copy. Space or the countdown returns to results.
- At the final results, **M** runs the optional VDC March test. Space or the 20-second countdown repeats the extended diagnostics. The March result has the same automatic repeat countdown.

Software countdowns are calibrated for a stock Z80. A different CPU speed changes elapsed time. SID tones are a listening test; a printed message confirms that the firmware issued the sequence. [Implementation details, address ranges and full controls](docs/technical-notes.md) describe the checks and protected VRAM areas.

## Alternative C128 Z80 dead-test ROMs

Two alternative diagnostic archives downloaded from the Forum64 [C128 Dead Test thread](https://www.forum64.de/index.php?thread/137369-c128-dead-test/) are preserved here for reference, with their original contents:

| Archive | Contents | Main-RAM requirements and reporting limits |
|---|---|---|
| [Z80_Dead_Test_v1.05.zip](reference/Z80_Dead_Test_v1.05.zip) | Kinzi's Z80 Dead Test, with a VDC RAM test added by j_128; source, ROM, documentation and example images | Starts without working main RAM and tests `$2000–$23FF` without a stack. After this area passes, it supplies the stack and variables for further tests. Error text and glyphs use main RAM on the VIC, so a RAM fault can make the report unreadable; the border still signals failure. The VDC provides startup color indicators rather than an independent text report. |
| [c128z80dt2.zip](reference/c128z80dt2.zip) | Z80DT 2.0 ROMs with international (`int`) and German DIN (`din`) character sets | Initial tests run from ROM with state and return addresses in CPU registers. Later tests of upper RAM in other banks execute a copy of the code from RAM. The VIC text display also depends on main RAM, so readable error details are not guaranteed when that memory fails. |

Both alternatives can start without working main RAM; that capability is not unique to this project. **This firmware addresses their reporting limitation by showing the startup RAM result, including the failing address and expected/actual bytes, on the VDC using its separate VRAM.** The startup test keeps its state in CPU registers and ROM, and only enables the VIC text display after main RAM passes. This makes the initial report independent of the main RAM being tested, provided the VDC and its VRAM work.

## Credits and provenance

The [Commodore C-128 Service Manual (PDF)](reference/c128-service-manual.pdf) is the preliminary August 1985 edition (PN 314001-07). The local copy was downloaded from [Manualzz](https://manualzz.com/doc/57494847/commodore-c-128-service-manual).

The register-only ROM sequencing technique and choice of March patterns draw on David Giller's [TRS-80 diagnostic ROM](https://github.com/misterblack1/trs80-diagnosticrom), particularly its [ROM stack sequencing](https://github.com/misterblack1/trs80-diagnosticrom/blob/82f372b/spt.md) and [March routine](https://github.com/misterblack1/trs80-diagnosticrom/blob/82f372b/inc/memtestmarch.asm). The C128 MMU, dual-display and keyboard implementation is specific to this firmware.

`glyphs.inc` contains 64 uppercase/graphics glyphs from Commodore character ROM 390059-01. `video_tables.inc` contains the 116 bytes of VIC/VDC initialization parameters previously read from C128 KERNAL `$E2C7–$E33A`. These small data tables are included explicitly so the firmware build is independent of a system ROM image. VICE, Pasmo and the alternative emulators are separate third-party projects fetched into the ignored tools cache.

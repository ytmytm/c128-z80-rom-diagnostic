# Emulator validation

The supported reproducible baseline is **unmodified VICE 3.8**, built by `make tools-vice`. The build downloads the official release archive and verifies SHA-256 `1d7dc4d0f2bbcc2a871bb954ff4a5df63048dea9c16f5f1e9bc8260fa41a1004` before compiling. Its full source and build log remain in ignored `tools/`. The diagnostics require no emulator patches. On 2026-12-02, a clean build of this archive passed `check-full`, `check-countdowns` and `check-configs` under Xvfb on x86-64 Linux, using the standalone FF-filled images and auxiliary FF ROM placeholders. All 52 archived C128/Z80 source files matched the extracted source tree byte for byte. No VICE patch is required. Hosted builds repeat these checks on x86-64 and ARM64; inspect the matching Actions run for each revision.

The older distribution VICE 3.6.1 could stop at `PASS 61435 EXTENDED - EDITOR UNAVAILABLE` because its Z80 ROM mapping did not expose the `$CF19` extension as expected. Use the pinned baseline for full-coverage automated tests. The firmware retains its explicit partial-result message for this condition.

All auxiliary emulator ROM slots receive generated `$FF` placeholders. Only the diagnostic KERNAL image contains executable firmware. The emulators still provide the emulated devices and their timing. VICE starts with randomized main RAM, a dummy sound device, and a stopped drive 8.

- `make check` / `make check-full` test startup, full bank 0, real keyboard matrix input, and faults under the ROM/MMU overlays.
- `make check-countdowns` verifies all five 20-second waits without CIA timer progress.
- `make check-configs` tests 128/256 KiB main RAM and 16/64 KiB VRAM, memory restoration, both patterns, block operations, keyboard controls, direct-bank/aperture disagreement and injected RAM/VRAM faults.

`docs/images/` contains screenshots generated with this standalone firmware. Error screenshots use deliberate monitor fault injection and are labelled in the README.

Kernal64 1.9.0 and Z64K have also run earlier versions through VDC March PASS. `make kernal64` and `make z64k` download their pinned distributions into `tools/`; Java 11 or newer is required. Historical evidence remains in the ignored `build/alt` directory from the original workspace. Those older runs used stock-based images. They are additional observations, not the reproducible baseline for the standalone FF-filled images.

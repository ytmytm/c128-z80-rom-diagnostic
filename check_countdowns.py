"""Check unattended transitions and software countdowns with stopped CIA timers."""
import re
import subprocess
import sys
from pathlib import Path

build = Path('build')
symbols = {}
for segment in ('boot', 'expansion'):
    symbols.update(re.findall(r'^(\w+)\s+EQU\s+([0-9A-F]+)H',
                             (build/f'{segment}.sym').read_text(), re.M))

def checkpoint(name):
    return f'break exec ${symbols[name]}\nx\ndelete\n'

panels = (('startup', 'scan_start', 'wait_expired', 9),
          ('attributes', 'wait_panel', 'countdown_expired', 16),
          ('instructions', 'wait_panel', 'countdown_expired', 16),
          ('bitmap', 'bitmap_poll', 'countdown_expired', None),
          ('results', 'scan_start', 'wait_expired', 16))
commands = 'cpu z80\nlogname "countdowns-monitor.log"\n'
for name, start, end, row in panels:
    commands += checkpoint(start)
    # Hold the keyboard inputs released and stop both timers in both CIAs.
    commands += 'bank io\n> dc01 ff\n> dc03 ff\n> dc0e 00\n> dc0f 00\n> dd0e 00\n> dd0f 00\n'
    for side in ('before', 'after'):
        if side == 'after':
            commands += 'log on\nstopwatch reset\n' + checkpoint(end)
            commands += 'stopwatch\nlog off\n'
        if row is None:
            commands += f'bank ram\nbsave "countdown-{name}-{side}.bin" 0 3840 3854\n'
        else:
            for bank, base, stride in (('vdc', 0, 80), ('ram', 0x2000, 40)):
                addr = base + row*stride
                commands += f'bank {bank}\nbsave "countdown-{name}-{side}-{bank}.bin" 0 {addr:04x} {addr+20:04x}\n'
commands += 'quit\n'
(build/'countdowns.mon').write_text(commands)
(build/'countdowns-monitor.log').unlink(missing_ok=True)
with (build/'countdowns.log').open('w') as log:
    subprocess.run([*sys.argv[1:], '-sounddev', 'dummy', '-sound', '-warp',
                    '-initbreak', 'reset', '-moncommands', 'countdowns.mon'],
                   cwd=build, stdout=log, stderr=subprocess.STDOUT, timeout=90, check=True)
clocks = list(map(int, re.findall(r'Stopwatch:\s+(\d+)',
                                (build/'countdowns-monitor.log').read_text())))
assert len(clocks) == len(panels), clocks
for (name, _, _, row), cycles in zip(panels, clocks):
    for side, digits in (('before', '20'), ('after', '00')):
        banks = ('ram', 'vdc') if row is not None else (None,)
        for bank in banks:
            suffix = f'-{bank}' if bank else ''
            raw = (build/f'countdown-{name}-{side}{suffix}.bin').read_bytes()
            text = bytes(c+64 if c < 32 else c for c in raw).decode()
            assert text == f'AUTO CONTINUE IN {digits} S', (name, side, bank, text)
    seconds = cycles / 985248
    assert 19 <= seconds <= 21, (name, seconds)
    print(f'{name}: 20 -> 00, automatic transition in {seconds:.2f} s with stopped CIA timers')

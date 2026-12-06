#!/usr/bin/env python3
"""tile_fwd_sweep.py: for MIN_DIST 1 to 6, the tile's size and clock speed and the program lengths.

    python3 syn/tile_fwd_sweep.py [--out build/fwd_sweep] [--jobs 3] [--min-dist 1 2 3 4 5 6]
    make fwd-sweep                                   (from src/components/tile/)

One row per MIN_DIST: the forwarding the tile keeps, LUTs and flip-flops (tools/synth.sh, AMD 7
series), clock speed for 2 seeds (tools/fmax.sh, ECP5-85, an estimate), and for every design the
compiler tests carry the program length at --latency MIN_DIST, with the NOPs the compiler added.
Reads src/components/tile/rtl/tile.f, src/components/tile/uvm/designs/ and src/components/compiler/tests/designs/. Writes the tools' output
under --out, one folder per MIN_DIST, and the table on stdout.
"""
import argparse
import concurrent.futures
import os
import pathlib
import re
import subprocess
import sys

TILE = pathlib.Path(__file__).resolve().parents[1]
ROOT = TILE.parent                       # src/components/
REPO = TILE.parents[2]                   # the repository root (tools/)
sys.path.insert(0, str(ROOT / 'compiler'))
from lanesim import compile as comp, netlist  # noqa: E402

# name: (top, files), as src/components/compiler/tests/test_designs.py carries them
DESIGNS = {
    'acc':         ('acc',         ['tile/uvm/designs/acc/acc.v']),
    'acc_checked': ('acc_checked', ['tile/uvm/designs/acc/acc.v', 'tile/uvm/designs/acc/acc_checked.v']),
    'acc_bug':     ('acc_checked', ['tile/uvm/designs/acc_bug/acc.v', 'tile/uvm/designs/acc/acc_checked.v']),
    'mac12':       ('mac12',       ['compiler/tests/designs/mac/mac.v', 'compiler/tests/designs/mac/mac12.v']),
}
FWD_REACH = 5          # tile_pkg: the oldest result the tile forwards


def hardware(n, out):
    """LUTs, flip-flops and the clock speed per seed of the tile built with MIN_DIST = n."""
    d = out / f'md{n}'
    s = subprocess.run([str(REPO / 'tools' / 'synth.sh'), 'tile', 'rtl/tile.f', str(d / 'synth'),
                        '--', f'-G MIN_DIST={n}'], cwd=TILE, capture_output=True, text=True)
    f = subprocess.run([str(REPO / 'tools' / 'fmax.sh'), 'tile', 'rtl/tile.f', str(d / 'fmax'),
                        '--', f'-G MIN_DIST={n}'], cwd=TILE, capture_output=True, text=True)
    if s.returncode or f.returncode:
        sys.exit(f'MIN_DIST {n}: synthesis or place and route failed:\n{s.stdout}{f.stdout}')
    luts, ffs = s.stdout.strip().splitlines()[-1].split()[1:3]
    mhz = re.findall(r'^seed (\d+)\s+\S+\s+([\d.]+) MHz', f.stdout, re.M)
    return int(luts), int(ffs), [float(m) for _, m in mhz]


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('--out', default='build/fwd_sweep')
    ap.add_argument('--jobs', type=int, default=3)
    ap.add_argument('--min-dist', type=int, nargs='+', default=[1, 2, 3, 4, 5, 6])
    args = ap.parse_args()
    out = (TILE / args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)

    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        hw = {n: pool.submit(hardware, n, out) for n in args.min_dist}

        nls = {}
        for name, (top, files) in DESIGNS.items():
            srcs = [str(ROOT / f) for f in files]
            nls[name] = netlist.load(netlist.synthesize(srcs, top, str(out / 'designs' / name)), top)
        lengths = {n: {name: comp.compile_netlist(nl, latency=n) for name, nl in nls.items()}
                   for n in args.min_dist}

        head = ['MIN_DIST', 'forwarding kept', 'LUTs', 'flip-flops', 'MHz seed 1', 'MHz seed 2']
        head += [f'{name} (+NOPs)' for name in DESIGNS]
        print('| ' + ' | '.join(head) + ' |')
        print('|' + '|'.join('---:' for _ in head) + '|')
        for n in args.min_dist:
            luts, ffs, mhz = hw[n].result()
            kept = 'none' if n > FWD_REACH else f'{n} to {FWD_REACH}' if n < FWD_REACH else '5'
            row = [str(n), kept, f'{luts:,}', f'{ffs:,}'] + [f'{m:.1f}' for m in mhz]
            row += [f'{len(p.words)} (+{p.n_nops})' for p in lengths[n].values()]
            print('| ' + ' | '.join(row) + ' |', flush=True)
    return 0


if __name__ == '__main__':
    sys.exit(main())

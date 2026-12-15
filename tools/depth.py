"""depth.py: count logic levels between registers, as a first look at clock speed on an ASIC.

    tools/depth.py --top <module> --flist <file list> [--swap <file>=<stub>] [--out <folder>]
    tools/depth.py --top tile --flist src/components/tile/rtl/tile.f \\
        --swap tile_sdp_ram.sv=src/components/tile/syn/tile_sdp_ram_stub.sv --out src/components/tile/build/depth

<file list> is the component's .f file (sources in compile order, relative to the list's folder).
--swap replaces one source with another (the source as the list writes it; one that is not in the
list stops the script), which is how a RAM gets replaced by a timing stub: a
module with the same ports whose inputs go into registers named in_we, in_re, in_waddr, in_raddr,
in_wdata and whose output comes out of a register named sram_array_q.

Yosys maps the module to simple 2-input gates and 2:1 muxes (its own techmap, which builds adders
and comparators as log-depth trees; abc would turn them back into ripple chains). Then, for every
flip-flop, this script finds the most gates on any path into it (unit delay: every gate counts 1,
an inverter 0, wires 0) and reports the worst per register. Paths that start at a module input
are counted separately from paths that start at a register, since in a real chip the inputs
would be registered too.

This is NOT timing. Real gates differ in delay, wires and fan-out add delay, and an SRAM's access
time is not a number of gates; a path that starts at an SRAM array output with no output register
is reported as "SRAM + n". It does show where a pipeline's critical paths are and how long they
are relative to each other, which is the question a stage split is meant to answer.
"""
import argparse
import json
import os
import re
import subprocess
import sys
from collections import defaultdict


def synth(top, files, out):
    os.makedirs(out, exist_ok=True)
    js = os.path.join(out, f'{top}.json')
    script = (f'read_slang {" ".join(files)} --top {top}; hierarchy -top {top}; proc; flatten; '
              f'synth -top {top} -noabc; opt_clean; write_json {js}')
    r = subprocess.run(['yosys', '-q', '-m', 'slang', '-p', script], capture_output=True, text=True)
    if r.returncode:
        sys.exit(f'yosys failed for {top}:\n{r.stdout[-2000:]}{r.stderr[-2000:]}')
    return js


def levels(js, top):
    """Worst arrival into each register: (from a register, from an SRAM array, from an input)."""
    m = json.load(open(js))['modules'][top]
    bitname, sram, inputs = {}, set(), set()
    for n, d in m['netnames'].items():
        for i, b in enumerate(d['bits']):
            if not isinstance(b, int):
                continue
            if 'sram_array_q' in n:
                sram.add(b)
            if n.startswith('$'):
                continue
            label = n if len(d['bits']) == 1 else f'{n}[{i}]'
            if b not in bitname or len(label) < len(bitname[b]):
                bitname[b] = label
    for p in m['ports'].values():
        if p['direction'] == 'input':
            inputs |= {b for b in p['bits'] if isinstance(b, int)}
    drv, ffs = {}, []
    for c in m['cells'].values():
        t, conn = c['type'], c['connections']
        if 'FF' in t or 'LATCH' in t:
            ffs.append(conn)
            continue
        dirs = c['port_directions']
        cost = 0 if t in ('$_NOT_', '$_BUF_') else 1
        ins = [b for p, bs in conn.items() if dirs[p] == 'input' for b in bs if isinstance(b, int)]
        for p, bs in conn.items():
            if dirs[p] == 'output':
                for b in bs:
                    drv[b] = (cost, ins)
    NONE = (-1, -1, -1)
    memo = {}

    def arr(b):
        if b in memo:
            return memo[b]
        if b not in drv:
            memo[b] = (-1, 0, -1) if b in sram else (-1, -1, 0) if b in inputs else (0, -1, -1)
            return memo[b]
        memo[b] = NONE                            # guards against combinational loops
        cost, ins = drv[b]
        best = NONE
        for i in ins:
            a = arr(i)
            best = tuple(max(x, y + cost if y >= 0 else -1) for x, y in zip(best, a))
        memo[b] = best
        return best

    sys.setrecursionlimit(100000)
    worst = defaultdict(lambda: NONE)
    for conn in ffs:
        reg = re.sub(r'\[\d+\]$', '', bitname.get(conn.get('Q', [None])[0], '?'))
        if 'sram_array_q' in reg:
            continue
        reg = re.sub(r'^(.*)\.in_(we|re|waddr|raddr|wdata)$', r'\1 (RAM \2)', reg)
        for p in ('D', 'E', 'R', 'S'):
            for b in conn.get(p, []):
                worst[reg] = tuple(max(x, y) for x, y in zip(worst[reg], arr(b)))
    return dict(worst)


def show(a):
    reg, sr, inp = a
    parts = []
    if sr >= 0:
        parts.append(f'SRAM + {sr}')
    if reg >= 0:
        parts.append(f'{reg}')
    s = ', '.join(parts) if parts else '-'
    return s + (f'   (host input: {inp})' if inp >= 0 else '')


def sources(flist, swaps):
    """The list's files with each --swap applied. A swap whose file is not in the list is an error:
    without the stub, the RAM would be measured as gates."""
    swap = dict(x.split('=', 1) for x in swaps)
    entries = open(flist).read().split()
    unused = [f for f in swap if f not in entries]
    if unused:
        sys.exit(f'depth.py: --swap {", ".join(unused)}: not an entry of {flist}')
    base = os.path.dirname(os.path.abspath(flist))
    return [swap.get(f, os.path.join(base, f)) for f in entries]


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('--top', required=True, help='module to measure')
    ap.add_argument('--flist', required=True, help='file list (.f) of its sources')
    ap.add_argument('--swap', action='append', default=[], metavar='FILE=STUB',
                    help='replace a source in the list with another file (a RAM timing stub)')
    ap.add_argument('--out', default='build/depth', help='output folder')
    ap.add_argument('--rows', type=int, default=16, help='registers to print, worst first')
    args = ap.parse_args()

    tools = os.path.join(os.environ.get('TOOLS', os.path.expanduser('~/tools')), 'oss-cad-suite', 'bin')
    if os.path.isdir(tools):
        os.environ['PATH'] = tools + os.pathsep + os.environ['PATH']
    files = sources(args.flist, args.swap)
    worst = levels(synth(args.top, files, args.out), args.top)
    print(f'{args.top}: gates on the longest path into each register (from registers / SRAM)')
    rows = sorted(worst.items(),
                  key=lambda kv: (-(kv[1][1] + 1000 if kv[1][1] > 0 else kv[1][0]), kv[0]))
    for reg, a in rows[:args.rows]:
        print(f'  {reg:<34s} {show(a)}')
    print(f'  worst register-to-register path: {max(a[0] for a in worst.values())} gates')
    with open(os.path.join(args.out, 'depth.json'), 'w') as f:
        json.dump({r: list(a) for r, a in worst.items()}, f, indent=1)
    print(f'all registers: {os.path.join(args.out, "depth.json")}')


if __name__ == '__main__':
    main()

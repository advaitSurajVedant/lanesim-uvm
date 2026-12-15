#!/usr/bin/env python3
"""scale: how large a design the compiler can split over the cluster today.

    python3 src/components/compiler/scale.py --copies 4 8 12
    python3 src/components/compiler/scale.py --aw 12 --copies 4 8 12    (tiles of 4,096 rows)

Builds a design of N independent copies of the multiply-accumulate test design (mac with 12-bit
operands, tests/designs/mac/mac.v), splits it over the cluster's tiles and prints one line per N:
the size of the design, the tiles it needs, how full they are and what one simulated cycle costs.
A design that does not fit prints the compiler's reason. Nothing is simulated.
src/components/compiler/README.md (Limits) holds the measured table.
"""
import argparse
import os
import sys
import time

from lanesim import image, isa, netlist, split

HERE = os.path.dirname(os.path.abspath(__file__))
MAC = os.path.join(HERE, 'tests', 'designs', 'mac', 'mac.v')
WIDTH, ACC_W = 12, 28
RUN_EXTRA = 9 + 7      # the cluster's run: L + 9 + X + S + C clocks, C = 7 (cluster/README.md, Timing)


def many_v(n):
    """Verilog of n copies of mac side by side, sharing only clk, clr and en."""
    lines = [f'module many{n} (input wire clk, input wire clr, input wire en,',
             f'  input wire [{WIDTH * n - 1}:0] a, input wire [{WIDTH * n - 1}:0] b,',
             f'  output wire [{ACC_W * n - 1}:0] acc);']
    for i in range(n):
        lines.append(
            f'  mac #(.WIDTH({WIDTH}), .ACC_W({ACC_W})) u{i} (.clk(clk), .clr(clr), .en(en), '
            f'.a(a[{WIDTH * i + WIDTH - 1}:{WIDTH * i}]), .b(b[{WIDTH * i + WIDTH - 1}:{WIDTH * i}]), '
            f'.acc(acc[{ACC_W * i + ACC_W - 1}:{ACC_W * i}]));')
    lines.append('endmodule')
    return '\n'.join(lines) + '\n'


def measure(n, tiles, rows, instr, latency, out):
    """One row of the table as a dict. 'fits' is False with 'why' when the split is refused."""
    os.makedirs(out, exist_ok=True)
    src = os.path.join(out, f'many{n}.v')
    with open(src, 'w') as f:
        f.write(many_v(n))
    nl = netlist.load(netlist.synthesize([src, MAC], f'many{n}', out), f'many{n}')
    row = {'copies': n, 'luts': len(nl.luts), 'flops': len(nl.flops)}
    t0 = time.time()
    try:
        cp = split.split(nl, tiles, rows=rows, instr=instr, latency=latency)
    except netlist.CompileError as e:
        row.update(fits=False, why=str(e), seconds=time.time() - t0)
        return row
    used = [p for p in cp.parts if p.prog.n_luts > 0]
    longest = max(len(p.prog.words) for p in cp.parts)
    row.update(fits=True, seconds=time.time() - t0, tiles=len(used),
               luts_min=min(p.prog.n_luts for p in used), luts_max=max(p.prog.n_luts for p in used),
               luts_run=sum(p.prog.n_luts for p in used),
               rows_max=max(p.prog.rows_used for p in used),
               entries=len(cp.entries), stalls=cp.stalls, longest=longest,
               clocks=longest + len(cp.entries) + cp.stalls + RUN_EXTRA)
    return row


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--copies', type=int, nargs='+', default=[4, 8, 12])
    ap.add_argument('--tiles', type=int, default=16)
    ap.add_argument('--aw', type=int, default=isa.DEFAULT_AW,
                    help=f'row address bits of the machine, {image.AW_MIN} to {image.AW_MAX}; '
                         'the defaults of --tile-rows and --tile-instr are 2^AW')
    ap.add_argument('--tile-rows', type=int, default=None)
    ap.add_argument('--tile-instr', type=int, default=None)
    ap.add_argument('--latency', type=int, default=4)
    ap.add_argument('--out', default='build/scale')
    args = ap.parse_args()
    if not image.AW_MIN <= args.aw <= image.AW_MAX:
        ap.error(f'--aw {args.aw}: the sizes word holds {image.AW_MIN} to {image.AW_MAX}')
    isa.set_aw(args.aw)
    args.tile_rows = isa.ROWS if args.tile_rows is None else args.tile_rows
    args.tile_instr = isa.ROWS if args.tile_instr is None else args.tile_instr

    print(f'{"copies":>6} {"LUTs":>6} {"FFs":>5} {"tiles":>5} {"LUTs per tile":>14} {"LUTs run":>9} '
          f'{"rows max":>8} {"copied":>6} {"longest":>7} {"clocks":>6} {"seconds":>7}')
    for n in args.copies:
        r = measure(n, args.tiles, args.tile_rows, args.tile_instr, args.latency,
                    os.path.join(args.out, f'many{n}'))
        head = f'{r["copies"]:>6} {r["luts"]:>6} {r["flops"]:>5}'
        if not r['fits']:
            print(f'{head}  does not fit: {r["why"]}')
            continue
        per_tile = f'{r["luts_min"]} to {r["luts_max"]}'
        print(f'{head} {r["tiles"]:>5} {per_tile:>14} {r["luts_run"]:>9} {r["rows_max"]:>8} '
              f'{r["entries"]:>6} {r["longest"]:>7} {r["clocks"]:>6} {r["seconds"]:>7.1f}')
    print('LUTs run: LUTs on all tiles together; above the design\'s LUTs when logic is computed on '
          'more than one tile.\ncopied: rows the exchange copies per simulated cycle. clocks: cluster '
          'clocks per simulated cycle, longest + copied + stalls + 16.')
    return 0


if __name__ == '__main__':
    sys.exit(main())

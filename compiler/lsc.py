#!/usr/bin/env python3
"""lsc: the LaneSim compiler.

    python3 compiler/lsc.py --top acc_checked --out tile/build/acc tile/bench/designs/acc/acc.v tile/bench/designs/acc/acc_checked.v

Runs Yosys, builds the tile program, writes build/<design>/{prog.hex, prog.lst, map.json,
program.json, design_map_pkg.sv, ref_lanes.sv}, then checks the program against the netlist on
random inputs.
"""
import argparse
import sys
import time

from lanesim import netlist, compile as comp, emit, model


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('srcs', nargs='+', help='Verilog source files')
    ap.add_argument('--top', required=True, help='top module to compile')
    ap.add_argument('--out', required=True, help='output directory')
    ap.add_argument('--latency', type=int, default=1,
                    help='slots between a write and the first read of it (1 = the tile forwards '
                         'results; 4 = v1 with its bypass off); pads with NOPs where needed')
    ap.add_argument('--banks', type=int, default=1, choices=(1, 4),
                    help='4: keep the v2 tile\'s bank rule (source k of every LUT in bank k)')
    ap.add_argument('--check-cycles', type=int, default=200,
                    help='random cycles to compare program vs netlist (0 = skip)')
    args = ap.parse_args()

    try:
        t0 = time.time()
        json_path = netlist.synthesize(args.srcs, args.top, args.out)
        t1 = time.time()
        nl = netlist.load(json_path, args.top)
        prog = comp.compile_netlist(nl, latency=args.latency, banks=args.banks)
        emit.write_all(prog, args.out, args.srcs)
        t2 = time.time()
    except netlist.CompileError as e:
        print(f'lsc: error: {e}', file=sys.stderr)
        return 1

    print(f'lsc: {args.top}: {prog.n_luts} LUTs + {prog.n_buffers} copies, {prog.n_flops} '
          f'flip-flops, {prog.levels} levels -> {len(prog.words)} instructions, '
          f'{prog.rows_used} rows (ff_base {prog.ff_base})'
          + (f', latency {prog.latency}: {prog.n_nops} NOPs' if prog.latency > 1 else '')
          + (f', 4 banks: {prog.n_bank_copies} bank copies' if prog.banks == 4 else ''))
    print(f'lsc: yosys {t1 - t0:.1f} s, compile {(t2 - t1) * 1000:.0f} ms, wrote {args.out}/')

    if prog.banks == 4:
        bad = comp.bank_violations(prog.words)
        if bad:
            print(f'lsc: bank check FAILED: {len(bad)} sources outside their bank, first at '
                  f'instruction {bad[0][0]}, source {bad[0][1]}')
            return 1
        print('lsc: bank check passed: every LUT reads source k from bank k')
    if args.check_cycles:
        bad = model.check(nl, prog, cycles=args.check_cycles)
        if bad:
            for c, sig, want, got in bad[:10]:
                print(f'lsc: MISMATCH cycle {c} {sig}: netlist {want}, program {got}')
            print(f'lsc: check FAILED: {len(bad)} mismatches')
            return 1
        print(f'lsc: check passed: program matches the netlist for {args.check_cycles} random '
              f'cycles on 64 lanes')
    return 0


if __name__ == '__main__':
    sys.exit(main())

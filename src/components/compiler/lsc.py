#!/usr/bin/env python3
"""lsc: the LaneSim compiler.

    python3 src/components/compiler/lsc.py --top acc_checked --out src/components/tile/build/acc src/components/tile/uvm/designs/acc/acc.v src/components/tile/uvm/designs/acc/acc_checked.v

Runs Yosys, builds the tile program, writes <out>/{prog.hex, prog.lst, map.json, program.json,
design_map_pkg.sv, ref_lanes.sv, image.hex}, then checks the program against the netlist on random
inputs. With --tiles N above 1 it splits the design over N tiles instead: <out>/tile<k>/ holds each
tile's files, and <out>/{xchg.hex, map.json, cluster_map_pkg.sv, ref_lanes.sv, image.hex} the cluster's.
src/components/compiler/README.md describes each step and each file.
"""
import argparse
import sys
import time

from lanesim import netlist, compile as comp, emit, image, isa, model, split


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('srcs', nargs='+', help='Verilog source files')
    ap.add_argument('--top', required=True, help='top module to compile')
    ap.add_argument('--out', required=True, help='output directory')
    ap.add_argument('--latency', type=int, default=comp.DEFAULT_LATENCY,
                    help='slots between a write and the first read of it; at least the MIN_DIST of '
                         f'the tile that runs it (default {comp.DEFAULT_LATENCY}); pads with NOPs')
    ap.add_argument('--check-cycles', type=int, default=200,
                    help='random cycles to compare program vs netlist (0 = skip)')
    ap.add_argument('--aw', type=int, default=isa.DEFAULT_AW,
                    help=f'row address bits of the machine, {image.AW_MIN} to {image.AW_MAX} '
                         f'(default {isa.DEFAULT_AW}); the format and the defaults below follow it')
    ap.add_argument('--tiles', type=int, default=1,
                    help='tiles in the cluster; above 1 the design is split over them')
    ap.add_argument('--tile-rows', type=int, default=None,
                    help='rows one tile may use (default 2^AW; smaller values force a split, for tests)')
    ap.add_argument('--tile-instr', type=int, default=None,
                    help='instructions one tile may use (default 2^AW; smaller values force a split, for tests)')
    ap.add_argument('--xchg-depth', type=int, default=None,
                    help='entries the exchange table holds (default 2^AW, the cluster\'s XCHG_DEPTH); '
                         'a design that needs more is refused')
    args = ap.parse_args()
    try:
        image.check_aw_flag(args.aw)
    except netlist.CompileError as e:
        print(f'lsc: error: {e}', file=sys.stderr)
        return 1
    isa.set_aw(args.aw)            # once, before anything is compiled
    apply_size_defaults(args)
    try:
        # the image's sizes word, checked before anything runs
        args.sizes = image.sizes_word(args.tiles, isa.AW, args.tile_instr, args.xchg_depth)
    except netlist.CompileError as e:
        print(f'lsc: error: {e}', file=sys.stderr)
        return 1
    if args.tiles > 1:
        return main_split(args)

    try:
        t0 = time.time()
        json_path = netlist.synthesize(args.srcs, args.top, args.out)
        t1 = time.time()
        nl = netlist.load(json_path, args.top)
        prog = comp.compile_netlist(nl, prog_depth=args.tile_instr, latency=args.latency)
        if prog.rows_used > args.tile_rows:
            raise netlist.CompileError(f'design needs {prog.rows_used} rows; one tile has '
                                       f'{args.tile_rows}')
        emit.write_all(prog, args.out, args.srcs, sizes=args.sizes)
        t2 = time.time()
    except netlist.CompileError as e:
        print(f'lsc: error: {e}', file=sys.stderr)
        return 1

    print(f'lsc: {args.top}: {prog.n_luts} LUTs + {prog.n_buffers} copies, {prog.n_flops} '
          f'flip-flops, {prog.levels} levels -> {len(prog.words)} instructions, '
          f'{prog.rows_used} rows (ff_base {prog.ff_base})'
          + f', latency {prog.latency}: {prog.n_nops} NOPs'
          + f', {prog.n_bank_copies} bank copies')
    print(f'lsc: yosys {t1 - t0:.1f} s, compile {(t2 - t1) * 1000:.0f} ms, wrote {args.out}/')
    print_flops(prog.flops)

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


def size_defaults():
    """The defaults of --tile-rows, --tile-instr and --xchg-depth for isa's AW: 2^AW each, the
    tile's DEFAULT_PROG_DEPTH and the cluster's DEFAULT_XCHG_DEPTH."""
    return {'tile_rows': isa.ROWS, 'tile_instr': isa.ROWS, 'xchg_depth': split.xchg_depth()}


def apply_size_defaults(args):
    """Set each of those flags that args has and that was not given (None) to its default."""
    for name, value in size_defaults().items():
        if name in vars(args) and getattr(args, name) is None:
            setattr(args, name, value)


def print_flops(flops):
    """How many flip-flops ref_lanes.sv has by name, and the names of those it has not."""
    left = emit.not_compared(flops)
    line = f'lsc: flip-flops by name in ref_lanes.sv: {len(flops) - len(left)} of {len(flops)}'
    if left:
        line += f'; {len(left)} not compared: ' + ', '.join(left[:8]) + (' ...' if len(left) > 8 else '')
    print(line)


def main_split(args):
    """--tiles N above 1: split the design over the cluster's tiles."""
    try:
        t0 = time.time()
        json_path = netlist.synthesize(args.srcs, args.top, args.out)
        t1 = time.time()
        nl = netlist.load(json_path, args.top)
        cp = split.split(nl, args.tiles, rows=args.tile_rows, instr=args.tile_instr,
                         latency=args.latency, xchg=args.xchg_depth)
        split.write_all(cp, args.out, args.srcs, sizes=args.sizes)
        t2 = time.time()
    except netlist.CompileError as e:
        print(f'lsc: error: {e}', file=sys.stderr)
        return 1

    print(f'lsc: {args.top}: {len(nl.luts)} LUTs, {len(nl.flops)} flip-flops, split over '
          f'{args.tiles} tiles of {args.tile_rows} rows and {args.tile_instr} instructions')
    for p in cp.parts:
        print(f'lsc:   tile{p.index}: {len(p.flops)} flip-flops, {len(p.mailboxes)} mailboxes, '
              f'{p.prog.n_luts} LUTs + {p.prog.n_buffers} copies -> {len(p.prog.words)} '
              f'instructions, {p.prog.rows_used} rows (ff_base {p.prog.ff_base})')
    print(f'lsc: exchange: {len(cp.entries)} entries, {cp.stalls} stalls')
    print(f'lsc: yosys {t1 - t0:.1f} s, split and compile {(t2 - t1) * 1000:.0f} ms, wrote {args.out}/')
    print_flops(cp.flops)

    bad = [(p.index, b) for p in cp.parts for b in comp.bank_violations(p.prog.words)]
    if bad:
        print(f'lsc: bank check FAILED: {len(bad)} sources outside their bank, first in tile '
              f'{bad[0][0]} at instruction {bad[0][1][0]}, source {bad[0][1][1]}')
        return 1
    print('lsc: bank check passed: every LUT reads source k from bank k, on every tile')
    bad = split.table_violations(cp)
    if bad:
        print(f'lsc: table check FAILED: {bad[0]}')
        return 1
    print('lsc: table check passed: no entry reads a row another writes, no row written twice')
    if args.check_cycles:
        bad = split.check(nl, cp, cycles=args.check_cycles)
        if bad:
            for c, sig, want, got in bad[:10]:
                print(f'lsc: MISMATCH cycle {c} {sig}: netlist {want}, cluster {got}')
            print(f'lsc: check FAILED: {len(bad)} mismatches')
            return 1
        print(f'lsc: check passed: the cluster matches the netlist for {args.check_cycles} random '
              f'cycles on 64 lanes')
    return 0


if __name__ == '__main__':
    sys.exit(main())

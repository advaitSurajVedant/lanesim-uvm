#!/usr/bin/env python3
"""Fuzz the bank allocator: random LUT netlists through lsc's back end with --banks 4.

    python3 compiler/fuzz_banks.py [--n 300] [--seed 1]      (or: make fuzz-banks)

Each netlist has random inputs, flip-flops and LUTs of 1-4 inputs, wired at random (a LUT reads
inputs, flip-flop outputs and earlier LUTs; flip-flop D comes from anywhere, including another
flip-flop or a constant; some LUTs read both a flip-flop and the LUT that feeds its next value).
Every compiled program must keep the bank rule and match the netlist on random inputs. The two
small designs in tile/bench/designs/ are far too few to trust the allocator on their own.
"""
import argparse
import random
import sys

from lanesim import compile as comp, model
from lanesim.netlist import Flop, Lut, Netlist, Port


def random_netlist(rng, n):
    nl = Netlist(top=f'fuzz{n}')
    net = iter(range(100, 1_000_000))
    ins = [next(net) for _ in range(rng.randint(1, 12))]
    nl.inputs = [Port('in', ins)]
    flops = [Flop(d=None, q=next(net), init=rng.randint(0, 1)) for _ in range(rng.randint(0, 20))]
    pool = ins + [f.q for f in flops]
    luts = []
    for _ in range(rng.randint(1, 120)):
        k = rng.randint(1, 4)
        srcs = rng.sample(pool, min(k, len(pool)))
        if rng.random() < 0.05:
            srcs[-1] = rng.choice(['0', '1'])
        lut = Lut(tt=rng.getrandbits(16), ins=srcs, out=next(net))
        luts.append(lut)
        pool.append(lut.out)
    for f in flops:
        f.d = rng.choice([rng.choice(luts).out] * 6 + [rng.choice(pool), rng.choice(['0', '1'])])
    nl.luts, nl.flops = luts, flops
    outs = rng.sample([l.out for l in luts], min(len(luts), rng.randint(1, 8)))
    nl.outputs = [Port('out', outs + [f.q for f in flops[:3]])]
    nl.names = {}
    nl.clock = 'clk'
    return nl


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--n', type=int, default=300)
    ap.add_argument('--seed', type=int, default=1)
    a = ap.parse_args()
    rng = random.Random(a.seed)
    bad = copies = instrs = 0
    for n in range(a.n):
        nl = random_netlist(rng, n)
        try:
            prog = comp.compile_netlist(nl, banks=4)
        except comp.CompileError as e:          # too many rows for one tile: skip, it is legal
            print(f'fuzz{n}: skipped ({e})')
            continue
        v = comp.bank_violations(prog.words)
        m = model.check(nl, prog, cycles=20, seed=n)
        copies += prog.n_bank_copies
        instrs += len(prog.words)
        if v or m:
            bad += 1
            print(f'fuzz{n}: {len(v)} bank violations, {len(m)} mismatches')
    print(f'fuzz-banks: {a.n} random netlists, {instrs} instructions, {copies} bank copies '
          f'({100.0 * copies / max(instrs, 1):.1f}%), {bad} failed')
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())

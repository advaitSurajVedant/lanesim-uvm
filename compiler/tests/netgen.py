"""Netlists for the tests: small ones built by hand, and random ones.

A netlist is what lanesim.netlist.load() returns after Yosys: LUTs of up to 4 inputs, flip-flops
on one clock, input and output ports. A net is an int, or the constant '0' or '1'.
"""
from lanesim.netlist import Flop, Lut, Netlist, Port


def make(inputs, luts, flops=(), outputs=(), top='t'):
    """inputs/outputs: [(name, [nets])]; luts: [(table, [input nets], output net)];
    flops: [(d net, q net, initial value)]."""
    nl = Netlist(top=top)
    nl.inputs = [Port(name, list(bits)) for name, bits in inputs]
    nl.outputs = [Port(name, list(bits)) for name, bits in outputs]
    nl.luts = [Lut(tt=tt, ins=list(ins), out=out) for tt, ins, out in luts]
    nl.flops = [Flop(d=d, q=q, init=init) for d, q, init in flops]
    nl.names = {}
    nl.clock = 'clk'
    return nl


def random_netlist(rng, n):
    """Random inputs, flip-flops and LUTs of 1-4 inputs, wired at random: a LUT reads inputs,
    flip-flop outputs and earlier LUTs; a flip-flop's D comes from anywhere, including another
    flip-flop or a constant; some LUTs read both a flip-flop and the LUT that feeds its next value.
    """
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


# Truth tables for 2-input LUTs: the index is {ins[1], ins[0]}
TT_AND2, TT_XOR2 = 0x8, 0x6

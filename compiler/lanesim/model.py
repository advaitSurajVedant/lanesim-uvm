"""Two small simulators used to check the compiler before any RTL runs.

TileModel     executes the program the way the instruction set says: rows, flip-flop pairs,
              LUT, EDGE. It has no pipeline and no memory banks.
NetlistModel  evaluates the Yosys netlist directly, with no rows or banks at all.

`check()` drives both with the same random inputs on every lane and compares every output in
every cycle. If they agree, the compiler's row allocation, flip-flop pairs, copies, levels and
output read rule are right. Values are bit-sliced: bit i of every Python int is lane i.
"""
import random
from . import isa


class TileModel:
    def __init__(self, ff_base, lanes):
        self.ff_base, self.mask = ff_base, (1 << lanes) - 1
        self.rows = [0] * isa.ROWS
        self.bank = 0

    def phys(self, addr, nb):
        in_ff = 1 if addr >= self.ff_base else 0
        return (addr & ~1) | ((addr & 1) ^ (in_ff & (self.bank ^ nb)))

    def write(self, f, value):
        self.rows[self.phys(*f)] = value & self.mask

    def read(self, f):
        return self.rows[self.phys(*f)]

    def run(self, words):
        """Run until EDGE, like one start/done handshake. Returns instructions executed."""
        for n, w in enumerate(words):
            op, tt, srcs, dst = isa.decode(w)
            if op == isa.OP_LUT:
                self.write(dst, isa.lut_eval(tt, [self.read(s) for s in srcs], self.mask))
            elif op == isa.OP_EDGE:
                self.bank ^= 1
                return n + 1
            elif op != isa.OP_NOP:
                raise RuntimeError(f'instruction {n}: unknown opcode {op}')
        raise RuntimeError('program has no EDGE')


class NetlistModel:
    def __init__(self, nl, lanes):
        self.nl, self.mask = nl, (1 << lanes) - 1
        self.q = {f.q: (self.mask if f.init else 0) for f in nl.flops}
        driver = {lut.out: lut for lut in nl.luts}
        self.order, seen = [], set()
        for lut in nl.luts:                        # depth-first topological order
            stack = [(lut, False)]
            while stack:
                node, expanded = stack.pop()
                if id(node) in seen:
                    continue
                if expanded:
                    seen.add(id(node))
                    self.order.append(node)
                    continue
                stack.append((node, True))
                for n in node.ins:
                    if n in driver and id(driver[n]) not in seen:
                        stack.append((driver[n], False))

    def cycle(self, inputs):
        """inputs: {port name: [lane-packed int per bit]}. Returns pre-edge outputs, then clocks."""
        val = {'0': 0, '1': self.mask}
        for p in self.nl.inputs:
            for net, v in zip(p.bits, inputs[p.name]):
                val[net] = v
        val.update(self.q)
        for lut in self.order:
            val[lut.out] = isa.lut_eval(lut.tt, [val[n] for n in lut.ins], self.mask)
        outs = {p.name: [val[n] for n in p.bits] for p in self.nl.outputs}
        self.q = {f.q: val[f.d] for f in self.nl.flops}
        return outs


def check(nl, prog, cycles=200, lanes=64, seed=1):
    """Compare the compiled program against the netlist on random inputs. Returns mismatches."""
    rng = random.Random(seed)
    tile, ref = TileModel(prog.ff_base, lanes), NetlistModel(nl, lanes)
    for f, v in prog.init:
        tile.write(f, tile.mask if v else 0)
    bad = []
    for c in range(cycles):
        inputs = {name: [rng.getrandbits(lanes) for _ in fields] for name, fields in prog.inputs}
        for name, fields in prog.inputs:
            for f, v in zip(fields, inputs[name]):
                tile.write(f, v)
        tile.run(prog.words)
        expect = ref.cycle(inputs)
        for name, fields in prog.outputs:
            for i, f in enumerate(fields):
                got, want = tile.read(f), expect[name][i]
                if got != want:
                    bad.append((c, f'{name}[{i}]', f'{want:0{lanes // 4}x}', f'{got:0{lanes // 4}x}'))
    return bad

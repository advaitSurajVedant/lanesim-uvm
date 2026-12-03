"""Step 2 of the compiler: turn the LUT netlist into a tile program.

1. Give every net a home: a row field (addr, nb) where its value lives.
     row 0           constant 0 (all lanes)
     row 1           constant 1 (all lanes)
     rows 2..        input port bits, then LUT outputs ("comb rows")
     ff_base..       flip-flop pairs: (pair, nb=0) holds Q, (pair, nb=1) holds the next value D
   A LUT whose output is a flip-flop's D writes straight into that flip-flop's next row.
   A flip-flop whose D comes from anywhere else (an input, a constant, another flip-flop, a LUT
   that already feeds a different flip-flop) gets a one-input copy LUT ("buffer").
2. Sort the LUTs into levels so every LUT runs after the LUTs it reads.
3. Emit one LUT instruction per node, then EDGE.

With latency > 1 (a tile that cannot forward results, such as v2 with its bypass off), step 3
schedules the LUTs so that every read comes at least `latency` slots after the write it needs:
it fills gaps with LUTs that are ready (longest remaining path first) and pads with NOPs only
when nothing is.

Outputs are read by the host after EDGE, but they must show the values before the clock edge
(what a testbench sees at the edge). EDGE flips which row of a pair is current, so for outputs
that live in flip-flop rows the read field uses the other bank: nb_read = nb ^ 1.
"""
from dataclasses import dataclass, field
from . import isa
from .netlist import CompileError

ROW_ZERO, ROW_ONE = 0, 1


@dataclass
class Node:
    kind: str        # 'lut' or 'buf'
    tt: int
    ins: list        # nets
    out: object      # net (for 'lut') or flip-flop index (for 'buf')
    level: int = 0


@dataclass
class Program:
    top: str
    words: list
    listing: list
    ff_base: int
    rows_used: int
    levels: int
    n_luts: int
    n_buffers: int
    n_flops: int
    inputs: list = field(default_factory=list)    # (name, [(addr, nb), ...]) LSB first
    outputs: list = field(default_factory=list)   # (name, [(addr, nb), ...]) read after EDGE
    init: list = field(default_factory=list)      # ((addr, nb), value) to write before cycle 0
    clock: str = ''
    latency: int = 1                              # slots between a write and its first read
    n_nops: int = 0
    steps: list = field(default_factory=list)     # the program as data, one dict per instruction
    rows: list = field(default_factory=list)      # what lives in each used row


def compile_netlist(nl, prog_depth=1024, latency=1):
    flop_of_q = {f.q: k for k, f in enumerate(nl.flops)}
    driver = {lut.out: i for i, lut in enumerate(nl.luts)}

    # ---- 1. homes -----------------------------------------------------------------------------
    home = {'0': ('row', ROW_ZERO), '1': ('row', ROW_ONE)}
    next_row = 2
    for port in nl.inputs:
        for net in port.bits:
            if net not in home:
                home[net] = ('row', next_row)
                next_row += 1

    nodes = []
    for lut in nl.luts:
        nodes.append(Node('lut', lut.tt, list(lut.ins), lut.out))
    # A LUT that drives a flip-flop's D writes into that flip-flop's next row (first one wins).
    for k, f in enumerate(nl.flops):
        if f.d in driver and f.d not in home:
            home[f.d] = ('ff', k, 1)
    for k, f in enumerate(nl.flops):
        home[f.q] = ('ff', k, 0)
    for lut in nl.luts:
        if lut.out not in home:
            home[lut.out] = ('row', next_row)
            next_row += 1
    for k, f in enumerate(nl.flops):
        if home.get(f.d) != ('ff', k, 1):
            nodes.append(Node('buf', isa.TT_BUF, [f.d], k))

    ff_base = next_row + (next_row & 1)          # flip-flop pairs start on an even row
    rows_used = ff_base + 2 * len(nl.flops)
    if rows_used > isa.ROWS:
        raise CompileError(f'design needs {rows_used} rows; one tile has {isa.ROWS}')

    def place(h):
        """Home -> (addr, nb)."""
        if h[0] == 'row':
            return h[1], 0
        return ff_base + 2 * h[1], h[2]

    def loc(net):
        if net not in home:
            raise CompileError(f'net {nl.names.get(net, net)} has no driver')
        return place(home[net])

    # ---- 2. levels (Kahn's algorithm, which also finds combinational loops) --------------------
    producer = {}
    for i, n in enumerate(nodes):
        if n.kind == 'lut':
            producer[n.out] = i
    users = {i: [] for i in range(len(nodes))}
    waiting = []
    for i, n in enumerate(nodes):
        deps = {producer[x] for x in n.ins if x in producer}
        waiting.append(len(deps))
        for d in deps:
            users[d].append(i)
    ready = [i for i in range(len(nodes)) if waiting[i] == 0]
    order = []
    while ready:
        i = ready.pop()
        order.append(i)
        for u in users[i]:
            nodes[u].level = max(nodes[u].level, nodes[i].level + 1)
            waiting[u] -= 1
            if waiting[u] == 0:
                ready.append(u)
    if len(order) != len(nodes):
        raise CompileError('combinational loop: some LUTs depend on their own output')
    order.sort(key=lambda i: (nodes[i].level, i))   # level by level, netlist order inside

    # ---- 3. emit -----------------------------------------------------------------------------
    def name(net):
        if net in ('0', '1'):
            return net
        label = nl.names.get(net, '$')
        if label.startswith('$'):                  # Yosys-made wire: name it by its row
            addr, nb = place(home[net])
            label = f't{addr}'
        return label

    def show(net):
        addr, nb = loc(net)
        return f'{addr}{"n" if nb else ""}:{name(net)}'

    words, listing, steps = [], [], []
    for i in schedule(order, nodes, producer, latency):
        if i is None:
            words.append(isa.encode(isa.OP_NOP))
            listing.append(f'{len(words) - 1:4d}       NOP         wait: a result is still in the pipeline')
            steps.append({'index': len(words) - 1, 'op': 'NOP'})
            continue
        n = nodes[i]
        srcs = [loc(x) for x in n.ins]
        if n.kind == 'lut':
            dst, what = loc(n.out), name(n.out)
            if home[n.out][0] == 'ff':
                what = f'next {name(nl.flops[home[n.out][1]].q)}'
        else:
            dst, what = place(('ff', n.out, 1)), f'next {name(nl.flops[n.out].q)} (copy)'
        words.append(isa.encode(isa.OP_LUT, n.tt, srcs, dst))
        listing.append(f'{len(words) - 1:4d}  L{n.level + 1:<3d} LUT  {n.tt:04x}  '
                       f'{", ".join(show(x) for x in n.ins):<44s} -> '
                       f'{dst[0]}{"n" if dst[1] else ""}  {what}')
        steps.append({'index': len(words) - 1, 'op': 'LUT', 'level': n.level + 1,
                      'copy': n.kind == 'buf', 'tt': n.tt,
                      'srcs': [{'addr': a, 'nb': b, 'name': name(x)}
                               for x, (a, b) in zip(n.ins, srcs)],
                      'dst': {'addr': dst[0], 'nb': dst[1]}, 'what': what})
    words.append(isa.encode(isa.OP_EDGE))
    listing.append(f'{len(words) - 1:4d}       EDGE        end of the simulated cycle: flip bank')
    steps.append({'index': len(words) - 1, 'op': 'EDGE'})
    if len(words) > prog_depth:
        raise CompileError(f'program needs {len(words)} instructions; one tile holds {prog_depth}')

    def read_field(net):
        addr, nb = loc(net)
        return (addr, nb ^ 1) if addr >= ff_base else (addr, 0)

    prog = Program(top=nl.top, words=words, listing=listing, ff_base=ff_base, latency=latency,
                   n_nops=sum(st['op'] == 'NOP' for st in steps),
                   rows_used=rows_used, levels=max((n.level for n in nodes), default=0) + 1,
                   n_luts=len(nl.luts), n_buffers=sum(n.kind == 'buf' for n in nodes),
                   n_flops=len(nl.flops), clock=nl.clock)
    prog.inputs = [(p.name, [loc(n) for n in p.bits]) for p in nl.inputs]
    prog.outputs = [(p.name, [read_field(n) for n in p.bits]) for p in nl.outputs]
    prog.init = [((ROW_ZERO, 0), 0), ((ROW_ONE, 0), 1)]
    for k, f in enumerate(nl.flops):
        addr = ff_base + 2 * k
        prog.init += [((addr, 0), f.init), ((addr, 1), f.init)]

    prog.steps = steps
    input_nets = {net for p in nl.inputs for net in p.bits}
    rows = {ROW_ZERO: {'addr': ROW_ZERO, 'role': 'const', 'name': '0'},
            ROW_ONE: {'addr': ROW_ONE, 'role': 'const', 'name': '1'}}
    for net, h in home.items():
        if h[0] == 'row' and h[1] not in rows:
            rows[h[1]] = {'addr': h[1], 'role': 'input' if net in input_nets else 'lut',
                          'name': name(net)}
    for k, f in enumerate(nl.flops):
        rows[ff_base + 2 * k] = {'addr': ff_base + 2 * k, 'role': 'flop', 'name': name(f.q),
                                 'init': f.init}
    prog.rows = [rows[a] for a in sorted(rows)]
    return prog


def schedule(order, nodes, producer, latency):
    """Issue order for the nodes, with None for a NOP, so that a node issues at least `latency`
    slots after every node it reads. latency 1 keeps `order` as it is (no gaps are possible)."""
    if latency <= 1:
        return list(order)
    pos = {i: k for k, i in enumerate(order)}
    deps = {i: {producer[x] for x in nodes[i].ins if x in producer} for i in order}
    users = {i: [] for i in order}
    for i in order:
        for d in deps[i]:
            users[d].append(i)
    height = {}                                   # longest path to the end, in slots
    for i in reversed(order):
        height[i] = 1 + max((height[u] + latency - 1 for u in users[i]), default=0)
    slot, out, t = {}, [], 0
    waiting = list(order)
    while waiting:
        ready = [i for i in waiting if all(d in slot and slot[d] + latency <= t for d in deps[i])]
        if ready:
            i = max(ready, key=lambda i: (height[i], -pos[i]))
            slot[i] = t
            out.append(i)
            waiting.remove(i)
        else:
            out.append(None)
        t += 1
    return out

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

The tile's state memory is 4 memory banks, and source k of a LUT must be a row of bank k
(bank = addr[2:1]; src/components/tile/README.md defines the rule). So step 1 also gives every row a bank, see
assign_banks(); step 3 then puts each LUT input in the source slot of its bank and permutes the
truth table to match. (banks = 1 lays the rows out with no such rule. The tile cannot run that
program; it is the plain layout the banked one was built on.)

Step 3 schedules the LUTs so that every read comes at least `latency` slots after the write it
needs: it fills gaps with LUTs that are ready (longest remaining path first) and pads with NOPs
only when nothing is. The default, 4, is the tile's MIN_DIST: it forwards results 4 and 5 slots
old, and flags a closer read. An unused source of a LUT reads its bank's constant 0 row, which no
LUT writes, so it is never a read too soon.

Outputs are read by the host after EDGE, but they must show the values before the clock edge
(what a testbench sees at the edge). EDGE flips which row of a pair is current, so for outputs
that live in flip-flop rows the read field uses the other bank: nb_read = nb ^ 1.
"""
import re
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
    latency: int = 4                              # slots between a write and its first read
    n_nops: int = 0
    banks: int = 4                                # 4: keeps the tile's bank rule
    n_bank_copies: int = 0                        # copy LUTs added to keep the bank rule
    steps: list = field(default_factory=list)     # the program as data, one dict per instruction
    rows: list = field(default_factory=list)      # what lives in each used row
    flops: list = field(default_factory=list)     # per flip-flop, netlist order: flop_entry()
    mailboxes: list = field(default_factory=list) # mailbox copies (none on one tile): mailbox_entry()


# A flip-flop name a testbench can use as a hierarchical reference into the RTL: public, made of
# identifier characters, dots and [index] (src/components/compiler/README.md, Flip-flops by name).
REF_NAME = re.compile(r'[A-Za-z_][A-Za-z0-9_$]*(\[\d+\])*(\.[A-Za-z_][A-Za-z0-9_$]*(\[\d+\])*)*\Z')


def flop_entry(nl, k, tile, row):
    """Flip-flop k of nl as the map lists it: its name, its reference name in the RTL (None if it
    has none: not compared), home tile, the first row of its pair, and its starting value."""
    f = nl.flops[k]
    rtl = nl.rtl_names.get(f.q)
    return {'name': rtl or nl.names.get(f.q, f'flop{k}'),
            'ref': rtl if rtl and REF_NAME.match(rtl) else None,
            'tile': tile, 'row': row, 'init': f.init}


def mailbox_entry(k, tile, row):
    """A mailbox copy of flip-flop k: row `row` (a plain row) of tile `tile`."""
    return {'flop': k, 'tile': tile, 'row': row}


def bank_of(addr):
    """The memory bank of a row: addr[2:1]. Both rows of a flip-flop pair agree."""
    return (addr >> 1) & 3


def bank_row(b, j):
    """The j-th free row of bank b above the 8 constant rows (row 2b = 0, 2b + 1 = 1)."""
    return 8 + 8 * (j // 2) + 2 * b + (j % 2)


DEFAULT_LATENCY = 4        # the tile's MIN_DIST (src/components/tile/rtl/tile_pkg.sv)


def compile_netlist(nl, prog_depth=None, latency=DEFAULT_LATENCY, banks=4):
    if prog_depth is None:
        prog_depth = isa.ROWS                     # the tile's default PROG_DEPTH: 2^AW
    if banks not in (1, 4):
        raise CompileError('banks must be 4 (the tile) or 1 (no bank rule)')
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

    pair_at = list(range(len(nl.flops)))          # flip-flop k lives in pair ff_base + 2 * pair_at[k]
    n_bank_copies = 0
    if banks == 4:
        ff_base, pair_at, n_bank_copies = assign_banks(nodes, home)
        rows_used = ff_base + 2 * (max(pair_at, default=-1) + 1)
    else:
        ff_base = next_row + (next_row & 1)      # flip-flop pairs start on an even row
        rows_used = ff_base + 2 * len(nl.flops)
    if rows_used > isa.ROWS:
        raise CompileError(f'design needs {rows_used} rows; one tile has {isa.ROWS}')

    def place(h):
        """Home -> (addr, nb)."""
        if h[0] == 'row':
            return h[1], 0
        return ff_base + 2 * pair_at[h[1]], h[2]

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

    words, listing, steps = [], [], []
    for i in schedule(order, nodes, producer, latency):
        if i is None:
            words.append(isa.encode(isa.OP_NOP))
            listing.append(f'{len(words) - 1:4d}       NOP         wait: a result is still in the pipeline')
            steps.append({'index': len(words) - 1, 'op': 'NOP'})
            continue
        n = nodes[i]
        srcs = [loc(x) for x in n.ins]
        tt = n.tt
        shown = [(x, f) for x, f in zip(n.ins, srcs)]         # (net, field) in source order
        if banks == 4:
            srcs, tt = bank_slots(n.ins, srcs, n.tt)
            by_field = {f: x for x, f in shown if x not in ('0', '1')}
            shown = [(by_field.get(f, str(f[0] & 1)), f) for f in srcs]
        if n.kind == 'lut':
            dst, what = loc(n.out), name(n.out)
            if home[n.out][0] == 'ff':
                what = f'next {name(nl.flops[home[n.out][1]].q)}'
        else:
            dst, what = place(('ff', n.out, 1)), f'next {name(nl.flops[n.out].q)} (copy)'
        words.append(isa.encode(isa.OP_LUT, tt, srcs, dst))
        listing.append(f'{len(words) - 1:4d}  L{n.level + 1:<3d} LUT  {tt:04x}  '
                       f'{", ".join(f"{a}{"n" if nb else ""}:{name(x)}" for x, (a, nb) in shown):<44s} -> '
                       f'{dst[0]}{"n" if dst[1] else ""}  {what}')
        steps.append({'index': len(words) - 1, 'op': 'LUT', 'level': n.level + 1,
                      'copy': n.kind == 'buf', 'tt': tt,
                      'srcs': [{'addr': a, 'nb': b, 'name': name(x)} for x, (a, b) in shown],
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
                   banks=banks, n_bank_copies=n_bank_copies,
                   n_nops=sum(st['op'] == 'NOP' for st in steps),
                   rows_used=rows_used, levels=max((n.level for n in nodes), default=0) + 1,
                   n_luts=len(nl.luts), n_buffers=sum(n.kind == 'buf' for n in nodes),
                   n_flops=len(nl.flops), clock=nl.clock)
    prog.inputs = [(p.name, [loc(n) for n in p.bits]) for p in nl.inputs]
    prog.outputs = [(p.name, [read_field(n) for n in p.bits]) for p in nl.outputs]
    n_const = 8 if banks == 4 else 2             # with banks, a 0 and a 1 in every bank
    prog.init = [((a, 0), a & 1) for a in range(n_const)]
    for k, f in enumerate(nl.flops):
        addr = ff_base + 2 * pair_at[k]
        prog.init += [((addr, 0), f.init), ((addr, 1), f.init)]

    prog.flops = [flop_entry(nl, k, 0, ff_base + 2 * pair_at[k]) for k in range(len(nl.flops))]
    prog.steps = steps
    input_nets = {net for p in nl.inputs for net in p.bits}
    rows = {a: {'addr': a, 'role': 'const', 'name': str(a & 1)} for a in range(n_const)}
    for net, h in home.items():
        if h[0] == 'row' and h[1] not in rows:
            rows[h[1]] = {'addr': h[1], 'role': 'input' if net in input_nets else 'lut',
                          'name': name(net)}
    for k, f in enumerate(nl.flops):
        a = ff_base + 2 * pair_at[k]
        rows[a] = {'addr': a, 'role': 'flop', 'name': name(f.q), 'init': f.init}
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


# ---- Memory banks ------------------------------------------------------------------------------
def assign_banks(nodes, home):
    """Give every row a bank so that no LUT reads two rows of the same bank, then lay the rows out.

    The things to place are rows (inputs and LUT results) and flip-flop pairs (Q and the next value
    share a bank, because the bank rule only flips addr[0]). Two of them conflict if one LUT reads
    both. That is graph colouring with 4 colours; DSatur (most-constrained first) does it for
    almost every netlist. Where it cannot, or where a LUT reads both rows of one pair, the LUT
    reads a copy of one input instead: a 1-input copy LUT into a fresh row of a free bank. Copies
    are shared between LUTs that need the same net in the same bank.

    Rewrites home (rows renumbered) and the nodes' inputs (copies), appends the copy nodes, and
    returns (ff_base, pair_at, number of copies).
    """
    def ent(net):
        h = home.get(net)
        if net in ('0', '1') or h is None:
            return None
        return ('row', h[1]) if h[0] == 'row' else ('ff', h[1])

    # co-read graph
    nbrs = {}
    for h in home.values():
        nbrs.setdefault(('row', h[1]) if h[0] == 'row' else ('ff', h[1]), set())
    for n in nodes:
        es = {ent(x) for x in n.ins} - {None}
        for a in es:
            nbrs[a] |= es - {a}

    # DSatur: colour the vertex whose neighbours already use the most colours, then the most
    # neighbours; take the lowest colour no neighbour has, or the least-used one if none is free
    colour = {}
    order = sorted(nbrs, key=lambda e: (e[0], e[1]))
    while len(colour) < len(nbrs):
        e = max((v for v in order if v not in colour),
                key=lambda v: (len({colour[u] for u in nbrs[v] if u in colour}), len(nbrs[v])))
        taken = [colour[u] for u in nbrs[e] if u in colour]
        free = [b for b in range(4) if b not in taken]
        colour[e] = free[0] if free else min(range(4), key=taken.count)

    # copies where a LUT still reads two inputs from one bank
    copies, n_copies, fresh = {}, 0, 0
    for n in list(nodes):
        used = {}
        for j, x in enumerate(n.ins):
            e = ent(x)
            if e is None:
                continue
            if colour[e] not in used:
                used[colour[e]] = j
                continue
            b = next(b for b in range(4)
                     if b not in used and all(ent(y) is None or colour[ent(y)] != b
                                              for y in n.ins[j + 1:]))
            if (x, b) not in copies:
                net = ('bank_copy', fresh)
                fresh += 1
                home[net] = ('row', -fresh)               # a new row, numbered below
                colour[('row', -fresh)] = b
                nodes.append(Node('lut', isa.TT_BUF, [x], net))
                copies[(x, b)] = net
                n_copies += 1
            n.ins[j] = copies[(x, b)]
            used[b] = j

    # lay out the rows of each bank above the constants, then the flip-flop pairs
    rows = sorted({h[1] for h in home.values() if h[0] == 'row' and h[1] not in (0, 1)},
                  key=lambda r: (r < 0, abs(r)))
    count = [0, 0, 0, 0]
    remap = {0: 0, 1: 1}
    for r in rows:
        b = colour[('row', r)]
        remap[r] = bank_row(b, count[b])
        count[b] += 1
    for net, h in list(home.items()):
        if h[0] == 'row':
            home[net] = ('row', remap[h[1]])
    top = max(remap.values(), default=7) + 1
    ff_base = max(8, (top + 7) // 8 * 8)                 # a multiple of 8: pair m is in bank m % 4
    n_ff = 1 + max((h[1] for h in home.values() if h[0] == 'ff'), default=-1)
    pair_at, count = [], [0, 0, 0, 0]
    for k in range(n_ff):
        b = colour.get(('ff', k), 0)
        pair_at.append(4 * count[b] + b)
        count[b] += 1
    return ff_base, pair_at, n_copies


def bank_slots(ins, srcs, tt):
    """Put input j in the source slot of its bank (constants in a free slot, reading that bank's
    constant row) and permute the truth table to match. Returns (4 source fields, table)."""
    slot = [None] * len(ins)
    for j, (x, (addr, nb)) in enumerate(zip(ins, srcs)):
        if x not in ('0', '1'):
            slot[j] = bank_of(addr)
    free = [b for b in range(4) if b not in slot]
    out = [(2 * b, 0) for b in range(4)]                 # unused slots read their bank's 0
    for j, x in enumerate(ins):
        if slot[j] is None:
            slot[j] = free.pop(0)
            out[slot[j]] = (2 * slot[j] + (x == '1'), 0)
        else:
            out[slot[j]] = srcs[j]
    assert len(set(slot)) == len(slot), 'two inputs of one LUT in the same bank'
    new_tt = 0
    for idx in range(16):                                # idx: the index as the tile forms it
        old = sum(((idx >> slot[j]) & 1) << j for j in range(len(ins)))
        new_tt |= ((tt >> old) & 1) << idx
    return out, new_tt


def bank_violations(words):
    """LUTs that break the bank rule: (instruction index, source slot) pairs."""
    bad = []
    for i, w in enumerate(words):
        op, _, srcs, _ = isa.decode(w)
        if op == isa.OP_LUT:
            bad += [(i, k) for k, (addr, _) in enumerate(srcs) if bank_of(addr) != k]
    return bad

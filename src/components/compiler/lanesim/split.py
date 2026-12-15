"""Splitting a design over the tiles of a cluster (src/components/compiler/README.md, "Splitting over tiles").

1. Sinks. Every flip-flop and every output bit is a sink, in netlist order: the flip-flops, then
   the output bits port by port. A sink's cone is every LUT between it and the flip-flops and
   inputs it reads. An output bit that is a flip-flop's Q is not a sink of its own: it is read
   from the tile that owns that flip-flop.
2. Fill. A sink goes into the current tile with its whole cone. If that tile's share no longer
   compiles into --tile-rows rows and --tile-instr instructions, the next tile starts. A LUT that
   two tiles need is computed on both.
3. Mailboxes. A flip-flop that a tile reads but does not own becomes an input row of that tile
   (its mailbox) and one exchange entry: copy the owner's current row into the mailbox after
   every run. A mailbox starts with the flip-flop's starting value.
4. Per tile. Each tile's share is a netlist of its own, compiled and emitted by the single-tile
   steps (compile.compile_netlist, emit.write_all), unchanged.
5. The table. Entries are ordered so that few reads have to wait for a write to their tile
   (order_entries); count_stalls() gives the clocks they still wait. Every source is a
   flip-flop row and every destination a mailbox, so the two table rules hold by construction;
   table_violations() checks them anyway.

src/components/cluster/README.md defines the exchange, the mailbox rows, the entry format and the stall rule.
"""
import json
import os
from dataclasses import dataclass, field
from types import SimpleNamespace

from . import compile as comp, emit, image, isa
from .model import NetlistModel, TileModel
from .netlist import CompileError, Netlist, Port

N_CONST = 8                 # rows 0-7: the constants of every tile program
# Clocks from an exchange read to the write of that row. cluster/rtl/cluster_pkg.sv: XCHG_LAG =
# ROW_RD_LAT + 1, with ROW_RD_LAT = 4 in tile/rtl/tile_pkg.sv. tests/test_split.py checks both.
XCHG_LAG = 5
TILE_BITS = 4               # a tile number on every port
# The copy entry's load word (cluster/README.md, Loading; XL_* in cluster_pkg.sv): two 32-bit
# halves, the source, then the destination, each the row field in 15:0 and the tile in 25:16.
XL_TILE = 16                # a tile's lowest bit in its half
XL_TILE_W = 10
XL_ROW_W = 16


# Sizes that follow AW are read from isa when they are needed, never kept here.
def xchg_depth():
    """Entries in the cluster's exchange table, its default XCHG_DEPTH: 2^AW, 1,024 at AW = 10."""
    return isa.ROWS


def xchg_hex_digits():
    """Hex digits of an xchg.hex line: the entry, 2 x (TILE_BITS + RW) bits, in whole bytes. 8 at
    AW = 10 and 11 (30 and 32 bits), 10 at 12 (34 bits)."""
    return 2 * ((2 * (TILE_BITS + isa.RW) + 7) // 8)


def __getattr__(name):
    """split.XCHG_DEPTH and split.XCHG_HEX_DIGITS, worked out from isa's AW when they are read."""
    if name == 'XCHG_DEPTH':
        return xchg_depth()
    if name == 'XCHG_HEX_DIGITS':
        return xchg_hex_digits()
    raise AttributeError(f'module {__name__!r} has no attribute {name!r}')


@dataclass
class Part:
    """One tile's share of the design."""
    index: int
    nl: Netlist
    prog: object                                   # compile.Program
    flops: list = field(default_factory=list)      # design flip-flops it owns (indices)
    mailboxes: list = field(default_factory=list)  # design flip-flops it reads from another tile


@dataclass
class Entry:
    """One exchange entry: copy (src_addr, src_nb) of src_tile into (dst_addr, dst_nb) of dst_tile."""
    src_tile: int
    src: tuple
    dst_tile: int
    dst: tuple
    flop: int = -1                                 # the design flip-flop it carries

    def word(self):
        """The entry as the table holds it, 2 x (TILE_BITS + RW) bits, 30 at AW = 10 (xchg.hex)."""
        return ((self.src_tile << (2 * isa.RW + TILE_BITS)) | (isa.field(*self.src) << (isa.RW + TILE_BITS))
                | (self.dst_tile << isa.RW) | isa.field(*self.dst))

    def load_words(self):
        """The entry's two load words: the source's, then the destination's, each the row field in
        15:0 and the tile in 25:16."""
        return tuple(_half(t, isa.field(*f)) for t, f in ((self.src_tile, self.src),
                                                          (self.dst_tile, self.dst)))


def _half(tile, field):
    """One half of a copy entry's load word."""
    if not 0 <= tile < 1 << XL_TILE_W:
        raise CompileError(f'tile {tile} does not fit the {XL_TILE_W} tile bits of a copy entry')
    if not 0 <= field < 1 << XL_ROW_W:
        raise CompileError(f'row field {field:#x} does not fit the {XL_ROW_W} bits of a copy entry')
    return (tile << XL_TILE) | field


@dataclass
class ClusterProgram:
    top: str
    tiles: int
    parts: list
    entries: list
    stalls: int
    clock: str = ''
    latency: int = comp.DEFAULT_LATENCY           # every tile program keeps reads this far behind writes
    inputs: list = field(default_factory=list)    # (name, [[(tile, (addr, nb)), ...] per bit])
    outputs: list = field(default_factory=list)   # (name, [(tile, (addr, nb)) per bit])
    init: list = field(default_factory=list)      # ((tile, (addr, nb)), value)
    flops: list = field(default_factory=list)     # per design flip-flop: compile.flop_entry()
    mailboxes: list = field(default_factory=list) # every mailbox copy: compile.mailbox_entry()

    def longest(self):
        return max(len(p.prog.words) for p in self.parts)


# ---- 1. Sinks and cones ------------------------------------------------------------------------
def _sinks(nl):
    """('ff', k) for every flip-flop, then ('out', port, bit) for every output bit that is not a
    flip-flop's Q."""
    q_of = {f.q for f in nl.flops}
    sinks = [('ff', k) for k in range(len(nl.flops))]
    for p, port in enumerate(nl.outputs):
        sinks += [('out', p, i) for i, net in enumerate(port.bits) if net not in q_of]
    return sinks


class _Splitter:
    def __init__(self, nl, rows, instr, latency):
        self.nl, self.rows, self.instr, self.latency = nl, rows, instr, latency
        self.driver = {lut.out: i for i, lut in enumerate(nl.luts)}
        self.flop_of_q = {f.q: k for k, f in enumerate(nl.flops)}
        self.inputs = {net for p in nl.inputs for net in p.bits if net not in ('0', '1')}
        self.memo = {}

    def cone(self, net):
        if net in self.memo:
            return self.memo[net]
        out, stack, seen = set(), [net], set()
        while stack:
            n = stack.pop()
            if n in seen or n not in self.driver:
                continue
            seen.add(n)
            i = self.driver[n]
            out.add(i)
            stack += list(self.nl.luts[i].ins)
        self.memo[net] = out
        return out

    def sink_net(self, s):
        return self.nl.flops[s[1]].d if s[0] == 'ff' else self.nl.outputs[s[1]].bits[s[2]]

    def build(self, index, sinks, extra_outputs=()):
        """The netlist of one tile's share: its sinks, their cones, its mailboxes.
        extra_outputs: (port, bit) output bits that are Qs of flip-flops this tile owns."""
        nl = self.nl
        own = sorted(s[1] for s in sinks if s[0] == 'ff')
        luts = set()
        for s in sinks:
            luts |= self.cone(self.sink_net(s))
        read = set()
        for i in luts:
            read |= set(nl.luts[i].ins)
        read |= {nl.flops[k].d for k in own}
        out_bits = {(s[1], s[2]) for s in sinks if s[0] == 'out'} | set(extra_outputs)
        read |= {nl.outputs[p].bits[b] for p, b in out_bits}
        mailboxes = sorted(self.flop_of_q[n] for n in read
                           if n in self.flop_of_q and self.flop_of_q[n] not in own)

        sub = Netlist(top=f'{nl.top}_tile{index}', clock=nl.clock, names=nl.names,
                      rtl_names=nl.rtl_names)
        for port in nl.inputs:
            bits = [n for n in port.bits if n in read and n in self.inputs]
            if bits:
                sub.inputs.append(Port(port.name, bits))
        if mailboxes:
            taken = {p.name for p in nl.inputs} | {p.name for p in nl.outputs}
            name = 'mailbox'
            while name in taken:
                name = '_' + name
            sub.inputs.append(Port(name, [nl.flops[k].q for k in mailboxes]))
        for p, port in enumerate(nl.outputs):
            bits = [n for b, n in enumerate(port.bits) if (p, b) in out_bits]
            if bits:
                sub.outputs.append(Port(port.name, bits))
        sub.luts = [lut for i, lut in enumerate(nl.luts) if i in luts]
        sub.flops = [nl.flops[k] for k in own]
        return sub, own, mailboxes

    def compile(self, sub):
        """Compile one share; None if it does not fit the tile."""
        try:
            prog = comp.compile_netlist(sub, prog_depth=self.instr, latency=self.latency)
        except CompileError as e:
            if 'one tile' in str(e):
                return None
            raise
        return prog if prog.rows_used <= self.rows else None


# ---- 2. Fill, 3. mailboxes, 4. per tile ---------------------------------------------------------
def split(nl, tiles, rows=None, instr=None, latency=comp.DEFAULT_LATENCY, xchg=None):
    """Split nl over `tiles` tiles of `rows` rows and `instr` instructions, with an exchange table
    of `xchg` entries (each 2^AW by default, isa). Returns a ClusterProgram. Raises CompileError if
    a sink does not fit one tile, the design needs more tiles than there are, or more entries than
    the table holds."""
    rows = isa.ROWS if rows is None else rows
    instr = isa.ROWS if instr is None else instr
    xchg = xchg_depth() if xchg is None else xchg
    if not 1 <= tiles <= 1 << TILE_BITS:
        raise CompileError(f'--tiles must be 1 to {1 << TILE_BITS}')
    sp = _Splitter(nl, rows, instr, latency)
    groups, cur = [], []
    for s in _sinks(nl):
        if sp.compile(sp.build(len(groups), cur + [s])[0]) is not None:
            cur.append(s)
            continue
        if not cur:
            raise CompileError(f'{_sink_name(nl, s)} and its logic do not fit one tile of {rows} '
                               f'rows and {instr} instructions')
        groups.append(cur)
        cur = [s]
        if sp.compile(sp.build(len(groups), cur)[0]) is None:
            raise CompileError(f'{_sink_name(nl, s)} and its logic do not fit one tile of {rows} '
                               f'rows and {instr} instructions')
    groups.append(cur)
    if len(groups) > tiles:
        raise CompileError(f'design needs {len(groups)} tiles of {rows} rows and {instr} '
                           f'instructions; the cluster has {tiles}')
    groups += [[] for _ in range(tiles - len(groups))]

    owner = {}
    for t, g in enumerate(groups):
        for s in g:
            if s[0] == 'ff':
                owner[s[1]] = t
    q_out = {}                                    # (port, bit) of an output that is a Q -> tile
    for p, port in enumerate(nl.outputs):
        for b, net in enumerate(port.bits):
            if net in sp.flop_of_q:
                q_out[(p, b)] = owner[sp.flop_of_q[net]]

    parts = []
    for t, g in enumerate(groups):
        sub, own, mailboxes = sp.build(t, g, [pb for pb, o in q_out.items() if o == t])
        prog = sp.compile(sub)
        if prog is None:
            raise CompileError(f'tile {t} no longer fits once its flip-flop outputs are added')
        parts.append(Part(t, sub, prog, own, mailboxes))

    cp = ClusterProgram(top=nl.top, tiles=tiles, parts=parts, entries=[], stalls=0, clock=nl.clock,
                        latency=latency)
    _make_map(nl, cp)
    cp.entries = order_entries(_entries(nl, cp, owner))
    if len(cp.entries) > xchg:
        raise CompileError(f'design needs {len(cp.entries)} exchange entries; the table holds '
                           f'{xchg}')
    _make_flops(nl, cp, owner)
    cp.stalls = count_stalls(cp.entries)
    return cp


def _sink_name(nl, s):
    if s[0] == 'ff':
        return f'flip-flop {nl.names.get(nl.flops[s[1]].q, s[1])}'
    port = nl.outputs[s[1]]
    return f'output {port.name}[{s[2]}]'


def flop_rows(prog, n_flops):
    """Row of each flip-flop of a tile program, in its netlist's order. compile_netlist writes the
    starting rows as the constants, then (row, nb = 0) and (row, nb = 1) of every flip-flop."""
    rows = []
    for k in range(n_flops):
        (a0, nb0), _ = prog.init[N_CONST + 2 * k]
        (a1, nb1), _ = prog.init[N_CONST + 2 * k + 1]
        assert a0 == a1 and (nb0, nb1) == (0, 1), 'unexpected starting-row order'
        rows.append(a0)
    return rows


def _make_map(nl, cp):
    """Where every input bit is written, every output bit read, every starting row set."""
    in_at = {}                                    # input net -> [(tile, field)]
    for part in cp.parts:
        for (name, fields), port in zip(part.prog.inputs, part.nl.inputs):
            for net, f in zip(port.bits, fields):
                in_at.setdefault(net, []).append((part.index, f))
    cp.inputs = [(port.name, [list(in_at.get(net, [])) for net in port.bits]) for port in nl.inputs]

    out_at = {}
    for part in cp.parts:
        for (name, fields), port in zip(part.prog.outputs, part.nl.outputs):
            for net, f in zip(port.bits, fields):
                out_at[(name, net)] = (part.index, f)
    cp.outputs = [(port.name, [out_at[(port.name, net)] for net in port.bits]) for port in nl.outputs]

    cp.init = []
    for part in cp.parts:
        cp.init += [((part.index, f), v) for f, v in part.prog.init]
        if part.mailboxes:
            fields = part.prog.inputs[-1][1]       # the mailbox port is the last input port
            for k, f in zip(part.mailboxes, fields):
                cp.init.append(((part.index, f), nl.flops[k].init))


def _entries(nl, cp, owner):
    rows = {p.index: flop_rows(p.prog, len(p.flops)) for p in cp.parts}
    at = {}                                       # design flip-flop -> its row in its owner
    for p in cp.parts:
        for j, k in enumerate(p.flops):
            at[k] = rows[p.index][j]
    out = []
    for p in cp.parts:
        if not p.mailboxes:
            continue
        fields = p.prog.inputs[-1][1]
        for k, f in zip(p.mailboxes, fields):
            out.append(Entry(owner[k], (at[k], 0), p.index, f, flop=k))
    return out


def _make_flops(nl, cp, owner):
    """Every flip-flop on the tile that owns it, and every mailbox copy of it on another tile."""
    rows = {p.index: flop_rows(p.prog, len(p.flops)) for p in cp.parts}
    at = {k: rows[p.index][j] for p in cp.parts for j, k in enumerate(p.flops)}
    cp.flops = [comp.flop_entry(nl, k, owner[k], at[k]) for k in range(len(nl.flops))]
    cp.mailboxes = []
    for p in cp.parts:
        if p.mailboxes:
            fields = p.prog.inputs[-1][1]          # the mailbox port is the last input port
            cp.mailboxes += [comp.mailbox_entry(k, p.index, f[0]) for k, f in zip(p.mailboxes, fields)]


# ---- 5. The table ------------------------------------------------------------------------------
def count_stalls(entries, lag=XCHG_LAG):
    """Clocks the exchange waits: a read waits while a write to its tile lands in the same clock,
    and a row is written `lag` clocks after it is read (src/components/cluster/README.md, Timing)."""
    writes, s = [], 0
    for e in entries:
        while len(writes) >= lag and writes[-lag] == e.src_tile:
            writes.append(None)
            s += 1
        writes.append(e.dst_tile)
    return s


def order_entries(entries, lag=XCHG_LAG):
    """An order with few stalls: the best of a few greedy orders (and the given one).

    A greedy order fills read slots one by one. In each slot it takes an entry whose source tile
    is not being written in that clock, and waits one clock only if there is none. Among the
    entries that can go, one greedy order prefers the source tile with the most entries left,
    the other the fewest; both then prefer the destination tile with the fewest reads left (its
    write blocks those reads) and then the given order."""
    best = list(entries)
    for most in (True, False):
        order = _greedy(entries, lag, most)
        if count_stalls(order, lag) < count_stalls(best, lag):
            best = order
    return best


def _greedy(entries, lag, most):
    left = list(entries)
    out, writes = [], []
    while left:
        busy = writes[-lag] if len(writes) >= lag else None
        ok = [e for e in left if e.src_tile != busy]
        if not ok:
            writes.append(None)
            continue
        n_src = {}
        for e in left:
            n_src[e.src_tile] = n_src.get(e.src_tile, 0) + 1
        sign = -1 if most else 1
        pick = min(ok, key=lambda e: (sign * n_src[e.src_tile], n_src.get(e.dst_tile, 0),
                                      left.index(e)))
        left.remove(pick)
        out.append(pick)
        writes.append(pick.dst_tile)
    return out


def _phys_key(tile, f, ff_base):
    addr, nb = f
    return (tile, addr, nb if addr >= ff_base else 0)


def table_violations(cp):
    """Entries that break a table rule: a row read by one entry and written by another, or a row
    written twice. Returns a list of messages."""
    ff = {p.index: p.prog.ff_base for p in cp.parts}
    bad, written = [], {}
    for i, e in enumerate(cp.entries):
        k = _phys_key(e.dst_tile, e.dst, ff[e.dst_tile])
        if k in written:
            bad.append(f'entries {written[k]} and {i} both write tile {e.dst_tile} row {e.dst}')
        written[k] = i
    for i, e in enumerate(cp.entries):
        k = _phys_key(e.src_tile, e.src, ff[e.src_tile])
        if k in written:
            bad.append(f'entry {i} reads tile {e.src_tile} row {e.src}, which entry {written[k]} writes')
    return bad


# ---- Self-check --------------------------------------------------------------------------------
class ClusterModel:
    """Every tile's program, then the exchange: the cluster as src/components/cluster/README.md defines it."""

    def __init__(self, cp, lanes):
        self.cp = cp
        self.tiles = [TileModel(p.prog.ff_base, lanes) for p in cp.parts]
        self.mask = (1 << lanes) - 1

    def write(self, tile, f, value):
        self.tiles[tile].write(f, value)

    def read(self, tile, f):
        return self.tiles[tile].read(f)

    def run(self):
        for t, p in zip(self.tiles, self.cp.parts):
            t.run(p.prog.words)
        for e in self.cp.entries:
            self.write(e.dst_tile, e.dst, self.read(e.src_tile, e.src))


def check(nl, cp, cycles=200, lanes=64, seed=1):
    """Compare the cluster model against the netlist on random inputs. Returns mismatches."""
    import random
    rng = random.Random(seed)
    cm, ref = ClusterModel(cp, lanes), NetlistModel(nl, lanes)
    for (t, f), v in cp.init:
        cm.write(t, f, cm.mask if v else 0)
    bad = []
    for c in range(cycles):
        inputs = {name: [rng.getrandbits(lanes) for _ in bits] for name, bits in cp.inputs}
        for name, bits in cp.inputs:
            for where, v in zip(bits, inputs[name]):
                for t, f in where:
                    cm.write(t, f, v)
        cm.run()
        expect = ref.cycle(inputs)
        for name, fields in cp.outputs:
            for i, (t, f) in enumerate(fields):
                got, want = cm.read(t, f), expect[name][i]
                if got != want:
                    bad.append((c, f'{name}[{i}]', f'{want:0{lanes // 4}x}', f'{got:0{lanes // 4}x}'))
    return bad


# ---- Output files ------------------------------------------------------------------------------
def write_all(cp, out_dir, srcs, sizes=None):
    """tile<k>/ with each tile's files (emit.write_all), then xchg.hex, map.json,
    cluster_map_pkg.sv, ref_lanes.sv and image.hex for the whole cluster. sizes: the image's sizes
    word (image.sizes_word), by default the default machine's. The image is built first: a design
    it refuses writes no file."""
    words = image.from_split(cp, sizes)
    os.makedirs(out_dir, exist_ok=True)
    for p in cp.parts:
        d = os.path.join(out_dir, f'tile{p.index}')
        emit.write_all(p.prog, d, srcs, with_image=False)
        os.remove(os.path.join(d, 'ref_lanes.sv'))    # a tile's share is not a module of its own
    with open(os.path.join(out_dir, 'xchg.hex'), 'w') as f:
        for e in cp.entries:
            f.write(f'{e.word():0{xchg_hex_digits()}x}\n')
    meta = {
        'top': cp.top, 'clock': cp.clock, 'tiles': cp.tiles, 'latency': cp.latency,
        'tile': [{'dir': f'tile{p.index}', 'ff_base': p.prog.ff_base,
                  'instructions': len(p.prog.words), 'rows_used': p.prog.rows_used,
                  'flops': len(p.flops),
                  'mailboxes': [_mailbox_name(p, k) for k in p.mailboxes]} for p in cp.parts],
        'inputs': [{'name': n, 'bits': [[[t, a, nb] for t, (a, nb) in where] for where in bits]}
                   for n, bits in cp.inputs],
        'outputs': [{'name': n, 'fields': [[t, a, nb] for t, (a, nb) in fs]} for n, fs in cp.outputs],
        'init': [[t, a, nb, v] for (t, (a, nb)), v in cp.init],
        'xchg': [[e.src_tile, e.src[0], e.src[1], e.dst_tile, e.dst[0], e.dst[1]] for e in cp.entries],
        'stalls': cp.stalls,
        'flops': emit.flops_json(cp.flops),
        'mailboxes': cp.mailboxes,
    }
    with open(os.path.join(out_dir, 'map.json'), 'w') as f:
        json.dump(meta, f, indent=2)
    _write_cluster_map_pkg(cp, os.path.join(out_dir, 'cluster_map_pkg.sv'), srcs)
    view = SimpleNamespace(top=cp.top, clock=cp.clock, flops=cp.flops,
                           inputs=[(n, bits) for n, bits in cp.inputs],
                           outputs=[(n, fs) for n, fs in cp.outputs])
    emit._write_ref_lanes(view, os.path.join(out_dir, 'ref_lanes.sv'))
    image.write(words, out_dir)


def _mailbox_name(part, k):
    net = part.nl.inputs[-1].bits[part.mailboxes.index(k)]
    return part.nl.names.get(net, f'flop{k}')


def _sv_list(values, fmt):
    return "'{" + ', '.join(fmt(v) for v in values) + '}' if values else "'{0}"


def _write_cluster_map_pkg(cp, path, srcs):
    ins = [(n if len(bits) == 1 else f'{n}[{i}]', where, n)
           for n, bits in cp.inputs for i, where in enumerate(bits)]
    outs = [(n if len(fs) == 1 else f'{n}[{i}]', tf, n) for n, fs in cp.outputs for i, tf in enumerate(fs)]
    wr = [(k, t, f) for k, (_, where, _) in enumerate(ins) for t, f in where]
    fld = lambda f: emit.sv_field(isa.field(*f))
    L = [f'// Generated by lsc.py from {", ".join(srcs)} (top: {cp.top}), split over {cp.tiles} '
         'tiles. Do not edit.',
         '// The testbench uses these constants to load the cluster, write inputs and read outputs.',
         '// Row fields are {nb, addr}, as a tile takes them; tiles are numbered from 0.',
         'package cluster_map_pkg;',
         f'  localparam string DESIGN_TOP = "{cp.top}";',
         f'  localparam int    TILES      = {cp.tiles};',
         f'  localparam int    LATENCY    = {cp.latency};   // every read at least this many slots after its write',
         f'  localparam int    N_IN       = {len(ins)};   // input bits per lane',
         f'  localparam int    N_OUT      = {len(outs)};   // output bits per lane',
         f'  localparam int    N_IN_WR    = {len(wr)};   // input row writes per cycle',
         f'  localparam int    N_INIT     = {len(cp.init)};',
         f'  localparam int    N_XCHG     = {len(cp.entries)};   // exchange entries (xchg.hex)',
         f'  localparam int    STALLS     = {cp.stalls};   // clocks the exchange waits per run',
         f'  localparam int    LONGEST    = {cp.longest()};   // the longest tile program',
         '',
         '  // Per tile: first flip-flop row, and instructions in tile<k>/prog.hex',
         f'  localparam int FF_BASE [TILES] = {_sv_list([p.prog.ff_base for p in cp.parts], str)};',
         f'  localparam int N_INSTR [TILES] = {_sv_list([len(p.prog.words) for p in cp.parts], str)};',
         '',
         '  // Every input row write: input bit IN_WR_BIT[i] goes to row IN_WR_FIELD[i] of tile IN_WR_TILE[i]',
         f'  localparam int          IN_WR_BIT   [N_IN_WR] = {_sv_list([k for k, _, _ in wr], str)};',
         f'  localparam int          IN_WR_TILE  [N_IN_WR] = {_sv_list([t for _, t, _ in wr], str)};',
         f'  localparam logic [{isa.RW - 1}:0] IN_WR_FIELD [N_IN_WR] = {_sv_list([f for _, _, f in wr], fld)};',
         '  // Output bit k: read row OUT_FIELD[k] of tile OUT_TILE[k] after the run (the pre-edge value)',
         f'  localparam int          OUT_TILE    [N_OUT]   = {_sv_list([tf[0] for _, tf, _ in outs], str)};',
         f'  localparam logic [{isa.RW - 1}:0] OUT_FIELD   [N_OUT]   = {_sv_list([tf[1] for _, tf, _ in outs], fld)};',
         '  // Rows to write before the first cycle: constants, flip-flops and mailboxes of every tile',
         f'  localparam int          INIT_TILE   [N_INIT]  = {_sv_list([t for (t, _), _ in cp.init], str)};',
         f'  localparam logic [{isa.RW - 1}:0] INIT_FIELD  [N_INIT]  = {_sv_list([f for (_, f), _ in cp.init], fld)};',
         f"  localparam bit          INIT_VALUE  [N_INIT]  = {_sv_list([v for _, v in cp.init], lambda v: f'1{chr(39)}b{v}')};",
         '',
         '  // Where each port sits in the per-lane vectors']
    pos = 0
    for n, bits in cp.inputs:
        L.append(f'  localparam int IN_{emit._ident(n)}_LSB = {pos}, IN_{emit._ident(n)}_W = {len(bits)};')
        pos += len(bits)
    pos = 0
    for n, fs in cp.outputs:
        L.append(f'  localparam int OUT_{emit._ident(n)}_LSB = {pos}, OUT_{emit._ident(n)}_W = {len(fs)};')
        pos += len(fs)
    L += ['', '  function automatic string in_bit_name(int k);', '    case (k)']
    L += [f'      {k}: return "{b}";' for k, (b, _, _) in enumerate(ins)]
    L += ['      default: return "?";', '    endcase', '  endfunction', '',
          '  function automatic string out_bit_name(int k);', '    case (k)']
    L += [f'      {k}: return "{b}";' for k, (b, _, _) in enumerate(outs)]
    L += ['      default: return "?";', '    endcase', '  endfunction', '',
          '  // Outputs whose name starts with "fail" are checks compiled into the design:',
          '  // a 1 means a rule broke in that lane in that cycle.',
          '  function automatic bit out_bit_is_check(int k);']
    checks = [k for k, (_, _, n) in enumerate(outs) if n.startswith('fail')]
    L.append(f'    return k inside {{{", ".join(map(str, checks))}}};' if checks else "    return 1'b0;")
    L += ['  endfunction']
    L += emit.flop_lines(cp.flops, cp.mailboxes)
    L += ['endpackage', '',
          '// The lane-level names (N_IN, N_OUT, port positions, bit names) under the name that',
          '// ref_lanes.sv and the design-level testbench classes import.',
          'package design_map_pkg;',
          '  import cluster_map_pkg::*;',
          '  export cluster_map_pkg::*;',
          'endpackage']
    with open(path, 'w') as f:
        f.write('\n'.join(L) + '\n')

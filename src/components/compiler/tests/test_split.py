"""C15 to C22, C34: splitting a design over the tiles of a cluster (tests/README.md).

The netlists are built by hand or at random (netgen), so these tests need no Yosys. Every split
gets the checks the command line runs: every tile's program keeps the bank rule, the exchange
table keeps both table rules, and the cluster model matches the netlist on random inputs.
"""
import pathlib
import random
import re

import pytest

import lsc
from lanesim import compile as comp, image, isa, split
from lanesim.netlist import CompileError
from netgen import TT_AND2, TT_XOR2, make, random_netlist

A, B, Y, Y2, Q, Q2 = 10, 11, 12, 13, 20, 21

RTL = pathlib.Path(__file__).resolve().parents[2]
TILE_PKG = RTL / 'tile' / 'rtl' / 'tile_pkg.sv'
CLUSTER_PKG = RTL / 'cluster' / 'rtl' / 'cluster_pkg.sv'
CLUSTER_SV = RTL / 'cluster' / 'rtl' / 'cluster.sv'


def assert_legal_and_equal(nl, cp, rows=isa.ROWS, instr=1024, cycles=30):
    for p in cp.parts:
        assert comp.bank_violations(p.prog.words) == []
        assert p.prog.rows_used <= rows and len(p.prog.words) <= instr
        assert isa.decode(p.prog.words[-1])[0] == isa.OP_EDGE
    assert split.table_violations(cp) == []
    assert split.check(nl, cp, cycles=cycles) == []


def swap_pair(init_q=0, init_q2=1):
    """Two flip-flops that read each other: q <= q2 ^ a, q2 <= q & b."""
    return make(inputs=[('a', [A]), ('b', [B])],
                luts=[(TT_XOR2, [Q2, A], Y), (TT_AND2, [Q, B], Y2)],
                flops=[(Y, Q, init_q), (Y2, Q2, init_q2)],
                outputs=[('q', [Q]), ('q2', [Q2])])


def test_each_sink_goes_to_a_tile_with_its_cone_and_tiles_fill_in_order():
    nl = swap_pair()
    cp = split.split(nl, 2, instr=2)            # one LUT and EDGE per tile
    assert [p.flops for p in cp.parts] == [[0], [1]]
    assert [len(p.prog.words) for p in cp.parts] == [2, 2]
    assert_legal_and_equal(nl, cp, instr=2)


def test_a_flip_flop_read_by_another_tile_gets_a_mailbox_and_one_entry():
    nl = swap_pair()
    cp = split.split(nl, 2, instr=2)
    assert cp.parts[0].mailboxes == [1] and cp.parts[1].mailboxes == [0]
    assert len(cp.entries) == 2
    for e in cp.entries:
        owner = cp.parts[e.src_tile]
        assert e.src[0] >= owner.prog.ff_base and e.src[1] == 0       # the current value
        assert e.dst[0] < cp.parts[e.dst_tile].prog.ff_base            # a plain row
        assert e.src_tile != e.dst_tile


def test_a_mailbox_starts_with_the_value_of_its_flip_flop():
    nl = swap_pair(init_q=1, init_q2=0)
    cp = split.split(nl, 2, instr=2)
    init = dict(cp.init)
    for e in cp.entries:
        assert init[(e.dst_tile, e.dst)] == nl.flops[e.flop].init
    assert_legal_and_equal(nl, cp, instr=2)


def test_an_input_read_by_two_tiles_is_written_to_both():
    # q <= a ^ b on tile 0, q2 <= a & b on tile 1: both tiles read a and b
    nl = make(inputs=[('a', [A]), ('b', [B])],
              luts=[(TT_XOR2, [A, B], Y), (TT_AND2, [A, B], Y2)],
              flops=[(Y, Q, 0), (Y2, Q2, 0)], outputs=[('q', [Q]), ('q2', [Q2])])
    cp = split.split(nl, 2, instr=2)
    inputs = dict(cp.inputs)
    assert sorted(t for t, _ in inputs['a'][0]) == [0, 1]
    assert sorted(t for t, _ in inputs['b'][0]) == [0, 1]
    assert cp.entries == []
    assert_legal_and_equal(nl, cp)


def test_an_output_is_read_from_the_tile_that_owns_its_sink_as_it_was_before_the_edge():
    nl = swap_pair()
    cp = split.split(nl, 2, instr=2)
    outputs = dict(cp.outputs)
    (t_q, (a_q, nb_q)), = outputs['q']
    (t_q2, (a_q2, nb_q2)), = outputs['q2']
    assert t_q == 0 and t_q2 == 1                        # the owners of the two flip-flops
    assert a_q >= cp.parts[0].prog.ff_base and nb_q == 1  # read the row that holds the old value
    assert a_q2 >= cp.parts[1].prog.ff_base and nb_q2 == 1
    assert_legal_and_equal(nl, cp, instr=2)


def test_unused_tiles_get_a_program_that_only_ends_the_run():
    nl = swap_pair()
    cp = split.split(nl, 4)
    assert len(cp.parts) == 4
    for p in cp.parts[1:]:
        assert [isa.decode(w)[0] for w in p.prog.words] == [isa.OP_EDGE]
    assert cp.entries == []
    assert_legal_and_equal(nl, cp)


def test_a_design_that_needs_more_tiles_than_the_cluster_has_is_an_error():
    with pytest.raises(CompileError, match='needs 2 tiles'):
        split.split(swap_pair(), 1, instr=2)


def test_a_sink_that_does_not_fit_one_tile_is_an_error():
    with pytest.raises(CompileError, match='do not fit one tile'):
        split.split(swap_pair(), 4, instr=1)


def test_a_design_that_needs_more_exchange_entries_than_the_table_holds_is_an_error():
    need = len(split.split(swap_pair(), 2, instr=2).entries)
    assert need == 2
    cp = split.split(swap_pair(), 2, instr=2, xchg=need)                 # at the limit
    assert len(cp.entries) == need
    assert_legal_and_equal(swap_pair(), cp)
    with pytest.raises(CompileError, match='needs 2 exchange entries; the table holds 1'):
        split.split(swap_pair(), 2, instr=2, xchg=need - 1)


def localparam(text, name):
    """The expression of `localparam int <name> = <expression>;` in a package's text."""
    return re.search(rf'localparam int {name}\s*=\s*([^;]+);', text).group(1)


def evaluate(expr, **names):
    """A package expression of numbers, +, - and <<, after the names given are replaced."""
    for name, value in names.items():
        expr = re.sub(rf'\b{name}\b', str(value), expr)
    assert re.fullmatch(r'[\d\s+\-<]+', expr), f'cannot evaluate {expr}'
    return eval(expr)


def default_aw(tile_pkg):
    """AW in tile_pkg.sv when the build does not set the macro LANESIM_AW."""
    m = re.search(r'`ifdef LANESIM_AW\b.*?`else\s*localparam int AW\s*=\s*(\d+);', tile_pkg, re.S)
    return int(m.group(1))


def test_the_tile_bits_and_the_table_depth_are_the_cluster_s():
    """TILE_BITS against TW in cluster_pkg.sv (the image's row word has a tile field of its own,
    10 bits, C27). The copy entry's load word against XL_* in cluster_pkg.sv. XCHG_DEPTH against
    the default of the cluster's parameter in cluster.sv: DEFAULT_XCHG_DEPTH = 1 << LAW in
    cluster_pkg.sv, LAW = AW from tile_pkg.sv at the macro's default. The defaults of --tile-instr
    and --xchg-depth in lsc.py against DEFAULT_PROG_DEPTH = ROWS = 1 << AW in tile_pkg.sv and that
    table depth. Any one file changing alone makes this fail."""
    tile_pkg, cluster_pkg = TILE_PKG.read_text(), CLUSTER_PKG.read_text()
    tw = int(re.search(r'localparam int TW\s*=\s*(\d+);', cluster_pkg).group(1))
    assert split.TILE_BITS == tw
    xl = {n: int(re.search(rf'localparam int {n}\s*=\s*(\d+);', cluster_pkg).group(1))
          for n in ('XL_TILE', 'XL_TILE_W', 'XL_ROW_W', 'XL_ROW', 'XL_HALF')}
    assert (split.XL_TILE, split.XL_TILE_W, split.XL_ROW_W) == (xl['XL_TILE'], xl['XL_TILE_W'], xl['XL_ROW_W'])
    assert xl['XL_ROW'] == 0 and xl['XL_HALF'] == 32           # load_words(): the field at bit 0, two 32-bit words
    aw = default_aw(tile_pkg)
    assert aw == isa.DEFAULT_AW == isa.AW
    law = evaluate(localparam(cluster_pkg, 'LAW'), AW=aw)
    xchg_depth = evaluate(localparam(cluster_pkg, 'DEFAULT_XCHG_DEPTH'), LAW=law)
    default = re.search(r'parameter int\s+XCHG_DEPTH\s*=\s*([^,)/]+)', CLUSTER_SV.read_text()).group(1)
    assert split.XCHG_DEPTH == evaluate(default, DEFAULT_XCHG_DEPTH=xchg_depth)
    rows = evaluate(localparam(tile_pkg, 'ROWS'), AW=aw)
    prog_depth = evaluate(localparam(tile_pkg, 'DEFAULT_PROG_DEPTH'), ROWS=rows)
    defaults = lsc.size_defaults()
    assert defaults['tile_instr'] == prog_depth
    assert defaults['xchg_depth'] == split.XCHG_DEPTH


def entry(src, dst):
    return split.Entry(src, (64, 0), dst, (9, 0))


def test_the_exchange_lag_is_the_one_in_the_cluster_package():
    """XCHG_LAG = ROW_RD_LAT + 1 in cluster_pkg.sv; ROW_RD_LAT is in tile_pkg.sv. Either file
    changing alone makes this fail."""
    row_rd_lat = int(re.search(r'localparam int ROW_RD_LAT\s*=\s*(\d+);', TILE_PKG.read_text()).group(1))
    expr = re.search(r'localparam int XCHG_LAG\s*=\s*([^;]+);', CLUSTER_PKG.read_text()).group(1)
    expr = expr.replace('ROW_RD_LAT', str(row_rd_lat))
    assert re.fullmatch(r'[\d\s+\-]+', expr), f'cannot evaluate XCHG_LAG = {expr}'
    assert split.XCHG_LAG == eval(expr)


def test_stalls_follow_the_rule_a_read_waits_for_a_write_to_its_tile():
    # a write lands 5 slots after its read; a read of that tile in that slot waits
    assert split.count_stalls([entry(0, 1)] * 5) == 0
    assert split.count_stalls([entry(0, 1)] * 5 + [entry(1, 0)]) == 5
    assert split.count_stalls([entry(0, 1), entry(1, 0)] * 3) == 1
    assert split.count_stalls([entry(0, 1), entry(0, 2), entry(2, 0), entry(0, 3), entry(0, 3), entry(1, 0)]) == 1


@pytest.mark.parametrize('seed', range(40))
def test_ordering_never_adds_stalls_and_keeps_every_entry(seed):
    rng = random.Random(seed)
    es = [split.Entry(rng.randrange(4), (64 + i, 0), rng.randrange(4), (8 + i, 0))
          for i in range(rng.randint(1, 60))]
    es = [e for e in es if e.src_tile != e.dst_tile] or [entry(0, 1)]
    order = split.order_entries(es)
    assert sorted(id(e) for e in order) == sorted(id(e) for e in es)
    assert split.count_stalls(order) <= split.count_stalls(es)


def test_ordering_puts_a_lone_entry_where_it_costs_least():
    es = [entry(0, 1)] * 14 + [entry(1, 0)]
    assert split.count_stalls(es) == 5
    assert split.count_stalls(split.order_entries(es)) == 1


def random_case(seed):
    """A random netlist and a small tile for it: 64 to 96 rows, 32 to 64 instructions (room for
    the NOPs of the default latency)."""
    rng = random.Random(seed)
    nl = random_netlist(rng, seed)
    return nl, rng.choice([64, 80, 96]), rng.choice([32, 48, 64])


@pytest.mark.parametrize('seed', range(120))
def test_random_netlists_split_over_small_tiles_match_their_netlist(seed):
    nl, rows, instr = random_case(seed)
    try:
        cp = split.split(nl, 16, rows=rows, instr=instr)
    except CompileError as e:                   # one sink's cone alone is bigger than a tile
        assert 'do not fit one tile' in str(e)
        return
    assert_legal_and_equal(nl, cp, rows=rows, instr=instr, cycles=20)
    owners = [k for p in cp.parts for k in p.flops]
    assert sorted(owners) == list(range(len(nl.flops)))            # every flip-flop owned once


def test_most_random_netlists_are_split_over_several_tiles():
    several = refused = 0
    for seed in range(120):
        nl, rows, instr = random_case(seed)
        try:
            cp = split.split(nl, 16, rows=rows, instr=instr)
        except CompileError:
            refused += 1
            continue
        several += sum(len(p.prog.words) > 1 for p in cp.parts) > 1
    assert several >= 60 and refused <= 10

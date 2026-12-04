"""C4 to C10: rows, flip-flop pairs, instruction order and the error cases (tests/README.md).

The netlists are built by hand (netgen.make), so these tests need no Yosys.
"""
import pytest

from lanesim import compile as comp, isa, model
from lanesim.netlist import CompileError
from netgen import TT_AND2, TT_XOR2, make

A, B, Y, Y2, Y3, Q, Q2 = 10, 11, 12, 13, 14, 20, 21


def luts_of(prog):
    return [isa.decode(w) for w in prog.words if isa.decode(w)[0] == isa.OP_LUT]


def assert_legal_and_equal(nl, prog):
    assert isa.decode(prog.words[-1])[0] == isa.OP_EDGE
    assert comp.bank_violations(prog.words) == []
    assert model.check(nl, prog, cycles=50) == []


def xor_into_flop():
    """q <= a ^ b, with both the LUT output and q as outputs."""
    return make(inputs=[('a', [A]), ('b', [B])], luts=[(TT_XOR2, [A, B], Y)],
                flops=[(Y, Q, 0)], outputs=[('q', [Q]), ('y', [Y])])


def test_a_lut_that_feeds_a_flip_flop_writes_its_next_row():
    nl = xor_into_flop()
    prog = comp.compile_netlist(nl)
    assert (prog.n_luts, prog.n_buffers, prog.n_flops) == (1, 0, 1)
    assert len(prog.words) == 2                                  # the LUT, then EDGE
    (_, _, _, (addr, nb)), = luts_of(prog)
    assert addr >= prog.ff_base and nb == 1
    assert prog.ff_base % 2 == 0 and prog.ff_base >= 8           # pairs start on an even row
    assert_legal_and_equal(nl, prog)


def test_outputs_are_read_as_they_were_before_the_edge():
    nl = xor_into_flop()
    prog = comp.compile_netlist(nl)
    (_, _, _, (ff_row, _)), = luts_of(prog)
    outputs = dict(prog.outputs)
    # After EDGE the pair has swapped: q's value from before the edge is now behind nb = 1, and
    # the LUT result that was written as "next" is now current.
    assert outputs['q'] == [(ff_row, 1)]
    assert outputs['y'] == [(ff_row, 0)]


def test_a_flip_flop_fed_by_an_input_or_another_flip_flop_gets_a_copy():
    nl = make(inputs=[('a', [A])], luts=[(TT_XOR2, [Q, Q2], Y)],
              flops=[(A, Q, 0), (Q, Q2, 1)], outputs=[('y', [Y]), ('q2', [Q2])])
    prog = comp.compile_netlist(nl)
    assert prog.n_buffers == 2                                   # one copy LUT per flip-flop
    assert_legal_and_equal(nl, prog)


def test_luts_run_after_the_luts_they_read():
    # given consumer first: y2 = y & a comes before y = a ^ b in the netlist
    nl = make(inputs=[('a', [A]), ('b', [B])],
              luts=[(TT_AND2, [Y, A], Y2), (TT_XOR2, [A, B], Y)], outputs=[('y2', [Y2])])
    prog = comp.compile_netlist(nl)
    levels = [s['level'] for s in prog.steps if s['op'] == 'LUT']
    assert levels == sorted(levels) and levels[0] == 1 and levels[-1] == 2
    assert_legal_and_equal(nl, prog)


def test_constant_inputs_read_a_constant_row():
    nl = make(inputs=[('a', [A])], luts=[(TT_AND2, [A, '1'], Y), (TT_XOR2, ['0', A], Y2)],
              outputs=[('y', [Y]), ('y2', [Y2])])
    assert_legal_and_equal(nl, comp.compile_netlist(nl))


def test_latency_keeps_reads_away_from_writes():
    # a chain of 3 LUTs: each must wait 6 slots for the one before it
    nl = make(inputs=[('a', [A]), ('b', [B])],
              luts=[(TT_XOR2, [A, B], Y), (TT_AND2, [Y, A], Y2), (TT_XOR2, [Y2, B], Y3)],
              outputs=[('y3', [Y3])])
    prog = comp.compile_netlist(nl, latency=6)
    assert prog.n_nops == 10 and len(prog.words) == 14
    last_write = {}
    for slot, word in enumerate(prog.words):
        op, _, srcs, dst = isa.decode(word)
        if op != isa.OP_LUT:
            continue
        for src in srcs:
            assert src not in last_write or slot - last_write[src] >= 6
        last_write[dst] = slot
    assert_legal_and_equal(nl, prog)


def test_a_combinational_loop_is_an_error():
    nl = make(inputs=[('a', [A])], luts=[(TT_AND2, [Y2, A], Y), (TT_AND2, [Y, A], Y2)],
              outputs=[('y', [Y])])
    with pytest.raises(CompileError, match='combinational loop'):
        comp.compile_netlist(nl)


def test_a_net_with_no_driver_is_an_error():
    nl = make(inputs=[('a', [A])], luts=[(TT_AND2, [A, 99], Y)], outputs=[('y', [Y])])
    with pytest.raises(CompileError, match='no driver'):
        comp.compile_netlist(nl)


def test_a_program_longer_than_program_memory_is_an_error():
    with pytest.raises(CompileError, match='instructions'):
        comp.compile_netlist(xor_into_flop(), prog_depth=1)


def test_a_design_with_more_rows_than_the_tile_is_an_error():
    flops = [(A, 1000 + k, 0) for k in range(600)]              # 600 pairs = 1,200 rows
    nl = make(inputs=[('a', [A])], luts=[(TT_AND2, [A, 1000], Y)], flops=flops,
              outputs=[('y', [Y])])
    with pytest.raises(CompileError, match='rows'):
        comp.compile_netlist(nl)

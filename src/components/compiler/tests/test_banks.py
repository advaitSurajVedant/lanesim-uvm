"""C11: the bank rule (tests/README.md). src/components/tile/README.md defines the rule."""
import random

import pytest

from lanesim import compile as comp, model
from netgen import TT_AND2, TT_XOR2, make, random_netlist

A, Y, Y2, Q = 10, 12, 13, 20


def test_a_lut_that_reads_both_rows_of_a_pair_gets_a_copy():
    # y feeds q's next value, and y2 reads both y and q: the two rows of one pair are always in
    # the same memory bank, so one of them has to be read through a copy in another bank.
    nl = make(inputs=[('a', [A])], luts=[(TT_XOR2, [A, Q], Y), (TT_AND2, [Y, Q], Y2)],
              flops=[(Y, Q, 0)], outputs=[('y2', [Y2])])
    prog = comp.compile_netlist(nl)
    assert prog.n_bank_copies >= 1
    assert comp.bank_violations(prog.words) == []
    assert model.check(nl, prog, cycles=50) == []


def test_bank_violations_finds_a_broken_program():
    nl = make(inputs=[('a', [A])], luts=[(TT_AND2, [A, '1'], Y)], outputs=[('y', [Y])])
    plain = comp.compile_netlist(nl, banks=1)          # rows in netlist order, no bank rule
    assert comp.bank_violations(plain.words) != []
    assert comp.bank_violations(comp.compile_netlist(nl).words) == []


@pytest.mark.parametrize('n', range(300))
def test_random_netlists_keep_the_bank_rule_and_match(n):
    nl = random_netlist(random.Random(n), n)
    try:
        prog = comp.compile_netlist(nl)
    except comp.CompileError as e:                     # more rows than one tile has: legal
        pytest.skip(str(e))
    assert comp.bank_violations(prog.words) == []
    assert model.check(nl, prog, cycles=20, seed=n) == []

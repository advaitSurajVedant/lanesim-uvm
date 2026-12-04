"""C3: the compiler's software model of the instruction set (tests/README.md)."""
import pytest

from lanesim import isa
from lanesim.model import TileModel

FF_BASE = 16


def test_edge_swaps_the_two_rows_of_a_flip_flop():
    m = TileModel(FF_BASE, lanes=64)
    m.write((8, 0), 0xF0)                              # an input row
    m.write((FF_BASE, 0), 0x01)                        # the flip-flop's current value
    prog = [isa.encode(isa.OP_LUT, isa.TT_BUF, [(8, 0)], (FF_BASE, 1)),   # next value = row 8
            isa.encode(isa.OP_EDGE)]
    assert m.read((FF_BASE, 0)) == 0x01
    assert m.run(prog) == 2
    assert m.read((FF_BASE, 0)) == 0xF0                # the next value became current
    assert m.read((FF_BASE, 1)) == 0x01                # and the old current value is behind it


def test_nb_is_ignored_below_ff_base():
    m = TileModel(FF_BASE, lanes=64)
    m.write((8, 1), 5)
    assert m.read((8, 0)) == 5


def test_nop_does_nothing():
    m = TileModel(FF_BASE, lanes=64)
    m.write((8, 0), 7)
    assert m.run([isa.encode(isa.OP_NOP), isa.encode(isa.OP_EDGE)]) == 2
    assert m.read((8, 0)) == 7


def test_a_program_with_no_edge_is_an_error():
    with pytest.raises(RuntimeError, match='no EDGE'):
        TileModel(FF_BASE, lanes=64).run([isa.encode(isa.OP_NOP)])


def test_an_unknown_opcode_is_an_error():
    with pytest.raises(RuntimeError, match='unknown opcode'):
        TileModel(FF_BASE, lanes=64).run([isa.encode(0x7), isa.encode(isa.OP_EDGE)])

"""C1 to C3: the instruction format and the LUT evaluation (tests/README.md)."""
import pathlib
import random
import re

from lanesim import isa

TILE_PKG = pathlib.Path(__file__).resolve().parents[2] / 'tile' / 'rtl' / 'tile_pkg.sv'


def test_each_field_is_where_the_spec_puts_it():
    assert isa.IW == 75
    assert isa.encode(isa.OP_LUT) == isa.OP_LUT << 71
    assert isa.encode(isa.OP_NOP, tt=0xFFFF) == 0xFFFF << 55
    for k, lsb in enumerate((11, 22, 33, 44)):          # src0, src1, src2, src3
        srcs = [(0, 0)] * 4
        srcs[k] = (isa.ROWS - 1, 1)
        assert isa.encode(isa.OP_NOP, srcs=srcs) == 0x7FF << lsb
    assert isa.encode(isa.OP_NOP, dst=(isa.ROWS - 1, 1)) == 0x7FF


def test_decode_undoes_encode():
    rng = random.Random(1)
    for _ in range(1000):
        op = rng.choice([isa.OP_NOP, isa.OP_LUT, isa.OP_EDGE])
        tt = rng.getrandbits(16)
        srcs = [(rng.randrange(isa.ROWS), rng.getrandbits(1)) for _ in range(4)]
        dst = (rng.randrange(isa.ROWS), rng.getrandbits(1))
        word = isa.encode(op, tt, srcs, dst)
        assert word < 1 << isa.IW
        assert isa.decode(word) == (op, tt, srcs, dst)


def test_lut_eval_is_a_table_lookup_in_every_lane():
    rng = random.Random(2)
    lanes = 64
    mask = (1 << lanes) - 1
    for _ in range(200):
        tt = rng.getrandbits(16)
        ins = [rng.getrandbits(lanes) for _ in range(4)]
        y = isa.lut_eval(tt, ins, mask)
        for lane in range(lanes):
            index = sum(((ins[k] >> lane) & 1) << k for k in range(4))
            assert (y >> lane) & 1 == (tt >> index) & 1


def test_format_matches_the_tile_package():
    """The tile's package is the implementation of the format; this file must agree with it."""
    sv = TILE_PKG.read_text()
    # AW at the macro's default: the build does not set LANESIM_AW
    aw = re.search(r'`ifdef LANESIM_AW\b.*?`else\s*localparam int AW\s*=\s*(\d+);', sv, re.S).group(1)
    assert int(aw) == isa.DEFAULT_AW == isa.AW
    opcodes = {name: int(value, 16) for name, value in re.findall(r"OP_(\w+)\s*=\s*4'h([0-9a-fA-F])", sv)}
    assert opcodes == {'NOP': isa.OP_NOP, 'LUT': isa.OP_LUT, 'EDGE': isa.OP_EDGE}
    struct = re.search(r'typedef struct packed \{([^}]*)\} instr_t;', sv).group(1)
    assert re.findall(r'(\w+);', struct) == ['op', 'tt', 'src3', 'src2', 'src1', 'src0', 'dst']

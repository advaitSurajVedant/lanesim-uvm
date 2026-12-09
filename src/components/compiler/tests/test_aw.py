"""C38 to C41: the compiler at an AW other than the default, 12 and 14 (tests/README.md).

isa.set_aw() is global, so every test here runs inside the fixture `aw`, which puts the default back.
"""
import pathlib
import random
import subprocess
import sys

import pytest

from lanesim import compile as comp, emit, image, isa, model, netlist, split
from lanesim.model import TileModel
from netgen import make, random_netlist

ROOT = pathlib.Path(__file__).resolve().parents[2]
DESIGNS = ROOT / 'tile' / 'uvm' / 'designs'
LSC = ROOT / 'compiler' / 'lsc.py'

# AW: (row field bits, instruction bits, prog.hex digits), from the table in ../README.md
SIZES = {12: (13, 85, 22), 14: (15, 95, 24)}


@pytest.fixture(params=sorted(SIZES))
def aw(request):
    isa.set_aw(request.param)
    yield request.param
    isa.set_aw(isa.DEFAULT_AW)


# ---- C38: the format follows AW ----------------------------------------------------------------
def test_the_sizes_follow_aw(aw):
    rw, iw, digits = SIZES[aw]
    assert (isa.AW, isa.ROWS, isa.RW, isa.IW, isa.WORD_HEX_DIGITS) == (aw, 1 << aw, rw, iw, digits)


def test_decode_undoes_encode_at_aw(aw):
    rng = random.Random(aw)
    for _ in range(500):
        op, tt = rng.getrandbits(4), rng.getrandbits(16)
        srcs = [(rng.randrange(isa.ROWS), rng.getrandbits(1)) for _ in range(4)]
        dst = (rng.randrange(isa.ROWS), rng.getrandbits(1))
        w = isa.encode(op, tt, srcs, dst)
        assert w < 1 << isa.IW
        assert isa.decode(w) == (op, tt, srcs, dst)


def test_a_row_field_with_the_top_address_bit_set_keeps_it(aw):
    top = isa.ROWS - 1                                 # the last row: every address bit set
    upper = 1 << (aw - 1)                              # the first row of the upper half
    assert isa.field(upper) >> (aw - 1) == 1
    assert isa.unfield(isa.field(top, 1)) == (top, 1)
    w = isa.encode(isa.OP_LUT, isa.TT_BUF, [(upper, 0)], (top, 1))
    op, tt, srcs, dst = isa.decode(w)
    assert srcs[0] == (upper, 0) and dst == (top, 1)
    assert w & (isa.ROWS - 1) == top                   # dst sits in the low RW bits
    assert (w >> isa.RW) & ((1 << isa.RW) - 1) == upper   # src0 just above it
    assert emit.sv_field(isa.field(top, 1)) == f"{isa.RW}'h{(1 << isa.RW) - 1:x}"


def test_the_model_reads_and_writes_rows_in_the_upper_half(aw):
    ff_base = isa.ROWS - 16                            # flip-flop pairs at the top of the tile
    m = TileModel(ff_base, lanes=64)
    src = (1 << (aw - 1)) + 3                          # an input row in the upper half
    m.write((src, 0), 0xF0)
    m.write((ff_base, 0), 0x01)
    prog = [isa.encode(isa.OP_LUT, isa.TT_BUF, [(src, 0)], (ff_base, 1)), isa.encode(isa.OP_EDGE)]
    assert m.run(prog) == 2
    assert m.read((ff_base, 0)) == 0xF0
    assert m.read((ff_base, 1)) == 0x01


# ---- C39: the sizes word carries AW ------------------------------------------------------------
def test_the_sizes_word_carries_aw_and_its_depths(aw):
    w = image.sizes_word(2)
    assert w & 0x7FF == 2
    assert (w >> 12) & 0xF == aw
    assert (w >> 16) & 0x1F == aw                      # program depth 2^AW
    assert (w >> 24) & 0x1F == aw                      # table depth 2^AW


def test_the_default_sizes_word_is_back_after_the_fixture():
    assert isa.AW == isa.DEFAULT_AW
    assert image.sizes_word(2) == 0x0A0AA002


# ---- C40: compiled programs at AW match their netlists ------------------------------------------
@pytest.mark.parametrize('seed', range(10))
def test_random_netlists_compile_and_match_at_aw(aw, seed):
    rng = random.Random(seed)
    nl = random_netlist(rng, seed)
    try:
        prog = comp.compile_netlist(nl)
    except netlist.CompileError:
        pytest.skip('a cone too large for one tile')
    assert all(w < 1 << isa.IW for w in prog.words)
    assert comp.bank_violations(prog.words) == []
    assert model.check(nl, prog, cycles=20) == []


def test_a_design_with_rows_above_half_the_tile_compiles_and_matches(aw):
    """Enough LUTs that rows above half the tile are used: the top address bit is set. Every LUT
    reads the same 4 inputs, so the bank rule puts the results in one bank, about 4 rows apart."""
    n = isa.ROWS // 8 + 64
    ins = [1, 2, 3, 4]
    luts = [(0x6996 ^ k, ins, 100 + k) for k in range(n)]
    nl = make(inputs=[('a', ins)], luts=luts, outputs=[('y', [100 + k for k in range(n)])])
    prog = comp.compile_netlist(nl)
    rows = [isa.decode(w)[3][0] for w in prog.words if isa.decode(w)[0] == isa.OP_LUT]
    assert max(rows) >= isa.ROWS // 2
    assert comp.bank_violations(prog.words) == []
    assert model.check(nl, prog, cycles=4, lanes=8) == []


def test_split_tiles_take_aw_rows_and_the_exchange_aw_entries(aw):
    assert split.xchg_depth() == isa.ROWS
    assert split.xchg_hex_digits() == 2 * ((2 * (split.TILE_BITS + isa.RW) + 7) // 8)
    rng = random.Random(aw)
    nl = random_netlist(rng, 1)
    cp = split.split(nl, 3, rows=96, instr=64)
    assert cp.tiles == 3 and len(cp.parts) == 3


# ---- C41: the command line with --aw ----------------------------------------------------------
def have_yosys():
    try:
        netlist.find_yosys()
        return True
    except netlist.CompileError:
        return False


@pytest.mark.skipif(not have_yosys(), reason='Yosys is not installed')
@pytest.mark.parametrize('tiles', [1, 2])
def test_command_line_with_aw_12_writes_wider_files_and_checks_them(tiles, tmp_path):
    files = [DESIGNS / 'acc' / 'acc.v', DESIGNS / 'acc' / 'acc_checked.v']
    r = subprocess.run([sys.executable, str(LSC), '--aw', '12', '--top', 'acc_checked',
                        '--out', str(tmp_path), '--tiles', str(tiles)] + [str(f) for f in files],
                       capture_output=True, text=True)
    assert r.returncode == 0, r.stdout + r.stderr
    assert 'check passed' in r.stdout
    progs = sorted(tmp_path.rglob('prog.hex'))
    assert progs
    for p in progs:
        assert all(len(line) == SIZES[12][2] for line in p.read_text().split())
    words = image.read(tmp_path / 'image.hex')
    assert (words[1] >> 12) & 0xF == 12
    pkg = next(tmp_path.rglob('*map_pkg.sv')).read_text()
    assert "13'h" in pkg and "11'h" not in pkg


@pytest.mark.parametrize('bad', ['9', '15'])
def test_command_line_refuses_an_aw_outside_10_to_14(bad, tmp_path):
    r = subprocess.run([sys.executable, str(LSC), '--aw', bad, '--top', 'acc',
                        '--out', str(tmp_path), str(DESIGNS / 'acc' / 'acc.v')],
                       capture_output=True, text=True)
    assert r.returncode != 0
    assert 'AW' in r.stderr or 'aw' in r.stderr
    assert not any(tmp_path.iterdir())

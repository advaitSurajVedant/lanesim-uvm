"""C38 to C42: the compiler at an AW other than the default, 12 and 14 (tests/README.md).

isa.set_aw() is global, so every test here runs inside the fixture `aw`, which puts the default back.
"""
import json
import random
import subprocess
import sys

import pytest

from conftest import DESIGNS, LSC, ROOT, requires_yosys
from lanesim import compile as comp, emit, image, isa, model, netlist, split
from lanesim.model import TileModel
from netgen import make, random_netlist

DOCGEN = ROOT / 'compiler' / 'docgen.py'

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
@requires_yosys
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


# ---- C42: map.json says the AW, and docgen.py takes it from there ------------------------------
def small_split_design():
    """One input, two LUTs, two flip-flops that read each other: splits over 2 tiles."""
    return make(inputs=[('a', [1])], luts=[(0x6666, [1, 21], 10), (0x8888, [1, 20], 11)],
                flops=[(10, 20, 0), (11, 21, 1)], outputs=[('q', [20, 21])])


def test_both_maps_say_the_aw(aw, tmp_path):
    nl = small_split_design()
    emit.write_all(comp.compile_netlist(nl), str(tmp_path / 'one'), ['small.v'])
    split.write_all(split.split(nl, 2, instr=2), str(tmp_path / 'two'), ['small.v'])
    for path in ('one/map.json', 'two/map.json', 'two/tile0/map.json', 'two/tile1/map.json'):
        assert json.loads((tmp_path / path).read_text())['aw'] == aw


def docgen(*args):
    return subprocess.run([sys.executable, str(DOCGEN)] + [str(a) for a in args],
                          capture_output=True, text=True)


def test_docgen_takes_the_aw_from_map_json_and_refuses_another(aw, tmp_path):
    emit.write_all(comp.compile_netlist(small_split_design()), str(tmp_path / 'b'), ['small.v'])
    r = docgen('--build', tmp_path / 'b', '--out', tmp_path / 'doc')
    assert r.returncode == 0, r.stdout + r.stderr
    assert f'of {isa.ROWS:,} slots' in next((tmp_path / 'doc').glob('*.md')).read_text()
    assert docgen('--build', tmp_path / 'b', '--out', tmp_path / 'doc', '--aw', aw).returncode == 0
    r = docgen('--build', tmp_path / 'b', '--out', tmp_path / 'doc2', '--aw', isa.DEFAULT_AW)
    assert r.returncode == 1 and f'compiled for AW {aw}' in r.stderr
    assert not (tmp_path / 'doc2').exists()


@pytest.mark.parametrize('bad', [image.AW_MIN - 1, image.AW_MAX + 1])
def test_docgen_refuses_an_aw_outside_10_to_14(bad, tmp_path):
    r = docgen('--build', tmp_path, '--out', tmp_path / 'doc', '--aw', bad)
    assert r.returncode == 1
    assert f'--aw {bad}: the sizes word holds {image.AW_MIN} to {image.AW_MAX}' in r.stderr

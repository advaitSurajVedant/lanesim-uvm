"""C25 to C28, C33, C35 to C37: the image, the compiled design as one stream of words for the CPU in
lanesim (tests/README.md).

parse() below reads an image by the table in ../README.md ("The image"), written apart from
lanesim/image.py. Each image is compared section by section with the files the compiler writes
beside it (prog.hex, xchg.hex, map.json): those are what the other testbenches load.
"""
import json
import random
import re
import subprocess
import sys

import pytest

from conftest import DESIGNS, LSC, ROOT, localparam, requires_yosys
from lanesim import compile as comp, emit, image, isa, split
from lanesim.netlist import CompileError
from netgen import TT_AND2, TT_XOR2, make, random_netlist

README = ROOT / 'compiler' / 'README.md'
A, B, Y, Y2, Q, Q2, F = 10, 11, 12, 13, 20, 21, 22


def parse(words):
    """The sections of an image, by the README's table. Row words become (flag, tile, addr, nb),
    copy entries (src_tile, src_addr, src_nb, dst_tile, dst_addr, dst_nb), as map.json has them."""
    it = iter(words)
    nxt = lambda: next(it)
    def field(f):
        return [f & (isa.ROWS - 1), f >> isa.AW]
    def row(w):
        assert w & 0x7C000000 == 0, f'{w:08x}: bits 30:26 must be 0'
        return (w >> 31, (w >> 16) & 0x3FF, *field(w & 0xFFFF))
    def half(w):
        assert w & 0xFC000000 == 0, f'{w:08x}: bits 31:26 of a copy entry word must be 0'
        return [(w >> 16) & 0x3FF, *field(w & 0xFFFF)]
    s = {'mark': nxt(), 'sizes': nxt(), 'progs': [], 'ff_base': []}
    s['tiles'] = s['sizes'] & 0x7FF
    for _ in range(s['tiles']):
        n = nxt()
        s['progs'].append([nxt() | (nxt() << 32) | (nxt() << 64) for _ in range(n)])
        s['ff_base'].append(nxt())
    s['xchg'] = [half(nxt()) + half(nxt()) for _ in range(nxt())]
    s['init'] = [row(nxt()) for _ in range(nxt())]
    s['inputs'] = [row(nxt()) for _ in range(nxt())]
    s['outputs'] = [row(nxt()) for _ in range(nxt())]
    s['sum'] = nxt()
    assert next(it, None) is None, 'words after the sum'
    return s


def rotl_sum(words):
    """The firmware's sum, written out as a rotation: s = rotl(s, 5) + w."""
    s = 0
    for w in words:
        s = ((((s << 5) | (s >> 27)) & 0xFFFFFFFF) + w) & 0xFFFFFFFF
    return s


def assert_image_matches_files(words, out):
    """The image's sections equal the split's files in out/: prog.hex, xchg.hex and map.json."""
    s = parse(words)
    meta = json.loads((out / 'map.json').read_text())
    assert s['mark'] == 0x4C534D32
    assert s['tiles'] == meta['tiles'] == len(meta['tile'])
    for k, t in enumerate(meta['tile']):
        hexw = [int(x, 16) for x in (out / t['dir'] / 'prog.hex').read_text().split()]
        assert s['progs'][k] == hexw and len(hexw) == t['instructions']
        assert s['ff_base'][k] == t['ff_base']
    assert s['xchg'] == meta['xchg']
    assert s['init'] == [(v, t, a, nb) for t, a, nb, v in meta['init']]
    want_in = [(int(k == 0), t, a, nb) for port in meta['inputs'] for where in port['bits']
               for k, (t, a, nb) in enumerate(where)]
    assert s['inputs'] == want_in
    want_out = [(int(p['name'].startswith('fail')), t, a, nb) for p in meta['outputs']
                for t, a, nb in p['fields']]
    assert s['outputs'] == want_out
    assert s['sum'] == rotl_sum(words[:-1])


def checked_pair():
    """q <= q2 ^ a, q2 <= q & b on two tiles; fail = q & q2 is a check output."""
    return make(inputs=[('a', [A]), ('b', [B])],
                luts=[(TT_XOR2, [Q2, A], Y), (TT_AND2, [Q, B], Y2), (TT_AND2, [Q, Q2], F)],
                flops=[(Y, Q, 0), (Y2, Q2, 1)],
                outputs=[('q', [Q]), ('fail', [F])])


# ---- C25: the image equals the split, section by section ----------------------------------------
def test_the_image_of_a_split_equals_its_files_section_by_section(tmp_path):
    nl = checked_pair()
    cp = split.split(nl, 2, instr=3)
    split.write_all(cp, str(tmp_path), ['hand-made'])
    words = image.read(tmp_path / 'image.hex')
    assert words == image.from_split(cp)
    assert_image_matches_files(words, tmp_path)
    s = parse(words)
    assert s['tiles'] == 2 and len(s['xchg']) == len(cp.entries) > 0
    assert [o[0] for o in s['outputs']] == [0, 1]                    # q, then the check fail


@pytest.mark.parametrize('seed', range(30))
def test_random_splits_give_images_equal_to_their_files(seed, tmp_path):
    rng = random.Random(seed)
    nl = random_netlist(rng, seed)
    try:
        cp = split.split(nl, 16, rows=rng.choice([64, 80, 96]), instr=rng.choice([32, 48, 64]))
    except CompileError:
        pytest.skip('one cone does not fit a tile')
    split.write_all(cp, str(tmp_path), ['random'])
    assert_image_matches_files(image.read(tmp_path / 'image.hex'), tmp_path)


def test_rows_of_one_input_bit_are_together_and_the_first_is_marked():
    # q <= a ^ b on tile 0, q2 <= a & b on tile 1: both tiles read a and b
    nl = make(inputs=[('a', [A]), ('b', [B])],
              luts=[(TT_XOR2, [A, B], Y), (TT_AND2, [A, B], Y2)],
              flops=[(Y, Q, 0), (Y2, Q2, 0)], outputs=[('q', [Q]), ('q2', [Q2])])
    cp = split.split(nl, 2, instr=2)
    rows = parse(image.from_split(cp))['inputs']
    assert [r[0] for r in rows] == [1, 0, 1, 0]                      # a on 2 tiles, then b
    assert sorted(r[1] for r in rows[:2]) == [0, 1] and sorted(r[1] for r in rows[2:]) == [0, 1]


def test_a_single_tile_program_gets_an_image_with_one_tile_and_no_table():
    prog = comp.compile_netlist(checked_pair())
    s = parse(image.from_program(prog))
    assert s['tiles'] == 1 and s['progs'] == [prog.words] and s['ff_base'] == [prog.ff_base]
    assert s['xchg'] == []
    assert s['init'] == [(v, 0, a, nb) for (a, nb), v in prog.init]
    assert all(r[0] == 1 and r[1] == 0 for r in s['inputs'])         # one row per input bit
    assert [r[0] for r in s['outputs']] == [0, 1]


# ---- C33: the firmware's limits --------------------------------------------------------------------
def wide(n_in, n_out):
    """n_in input bits; n_out output bits, output j a copy of input j mod n_in; a tree of XOR
    LUTs over every input and output bit into one flip-flop (its reads spread the rows over the
    four memory banks)."""
    net = iter(range(1000, 100000))
    ins = [next(net) for _ in range(n_in)]
    outs = [next(net) for _ in range(n_out)]
    luts = [(0x2, [ins[j % n_in]], o) for j, o in enumerate(outs)]
    level = ins + outs
    while len(level) > 1:
        nxt = []
        for k in range(0, len(level), 4):
            luts.append((0x6996, level[k:k + 4], next(net)))
            nxt.append(luts[-1][2])
        level = nxt
    return make(inputs=[('in', ins)], luts=luts, flops=[(level[0], next(net), 0)],
                outputs=[('y', outs)])


def test_input_rows_up_to_the_firmware_s_limit_and_no_more():
    s = parse(image.from_program(comp.compile_netlist(wide(image.MAX_IN_ROWS, 1))))
    assert len(s['inputs']) == image.MAX_IN_ROWS == 256
    with pytest.raises(CompileError, match='needs 257 input rows; the firmware keeps 256'):
        image.from_program(comp.compile_netlist(wide(image.MAX_IN_ROWS + 1, 1)))


def test_output_rows_up_to_the_firmware_s_limit_and_no_more():
    s = parse(image.from_program(comp.compile_netlist(wide(1, image.MAX_OUT_ROWS))))
    assert len(s['outputs']) == image.MAX_OUT_ROWS == 256
    with pytest.raises(CompileError, match='needs 257 output rows; the firmware keeps 256'):
        image.from_program(comp.compile_netlist(wide(1, image.MAX_OUT_ROWS + 1)))


def test_a_refused_image_writes_no_file(tmp_path):
    with pytest.raises(CompileError, match='input rows'):
        emit.write_all(comp.compile_netlist(wide(image.MAX_IN_ROWS + 1, 1)), str(tmp_path / 'out'), ['wide'])
    assert not (tmp_path / 'out').exists()


def test_a_tile_above_the_row_word_s_tile_bits_is_an_error():
    assert image.row_word(0, 1023, 0) == 1023 << 16
    with pytest.raises(CompileError, match=r'tile 1024 does not fit the 10 tile bits of a row word \(0 to 1023\)'):
        image.row_word(0, 1024, 0)
    with pytest.raises(CompileError, match='row field 0x10000 does not fit the 16 field bits'):
        image.row_word(0, 0, 0x10000)


# ---- C26: the sum ------------------------------------------------------------------------------
def test_the_sum_is_a_rotation_by_5_and_an_add():
    for seed in range(20):
        rng = random.Random(seed)
        words = [rng.getrandbits(32) for _ in range(rng.randint(0, 300))]
        assert image.checksum(words) == rotl_sum(words)
    assert image.checksum([]) == 0 and image.checksum([7]) == 7
    assert image.checksum([1, 0]) == 32 and image.checksum([1 << 31, 0]) == 16


def test_changing_any_one_word_changes_the_sum():
    words = image.from_split(split.split(checked_pair(), 2, instr=3))
    body = words[:-1]
    rng = random.Random(1)
    for k in range(len(body)):
        bad = list(body)
        bad[k] ^= 1 << rng.randrange(32)
        assert image.checksum(bad) != words[-1], f'word {k}'


def test_the_order_of_words_matters_to_the_sum():
    assert image.checksum([1, 2]) != image.checksum([2, 1])


# ---- C27: the README's table matches the code ----------------------------------------------------
def test_the_format_table_in_the_readme_matches_the_code():
    text = README.read_text()
    sec = text[text.index('### The image'):]
    sec = sec[:sec.index('\n## ')]
    rows = re.findall(r'^\| (\d) \| ([^|]+) \| ([^|]+) \|$', sec, re.M)
    assert [(int(o), w.strip()) for o, w, _ in rows] == image.LAYOUT
    assert f'`0x{image.MARK:08X}` (`LSM2`)' in rows[0][2]
    assert 'layout of `SIZES`' in rows[1][2]
    for k, flag in ((4, 'value'), (5, 'first'), (6, 'check')):
        assert f'{flag} in 31' in rows[k][2] and 'tile in 25:16, row field in 15:0' in rows[k][2]
    assert 'bits 31:0, 63:32, 95:64' in rows[2][2]
    assert 'source word, then its destination word' in rows[3][2]
    # the row word: flag in bit 31, the tile in 25:16, the field in 15:0
    assert image.row_word(1, 0x3FF, 0xFFFF) == 0x83FFFFFF
    assert image.FLAG_SHIFT == 31 and image.TILE_SHIFT == 16
    # the sizes word's table
    table = re.findall(r'^\| (\d+):(\d+) \| ([^|]+) \| ([^|]+) \|$', sec, re.M)
    assert [(int(lo), int(hi) - int(lo) + 1) for hi, lo, _, _ in table] == \
        [image.SIZES_TILES, image.SIZES_AW, image.SIZES_PROG, image.SIZES_XCHG]


# ---- C28: from the command line, on the accumulator --------------------------------------------
@requires_yosys
@pytest.mark.parametrize('tiles,instr', [(1, 1024), (2, 20), (3, 16)])
def test_command_line_writes_the_image_of_the_accumulator(tiles, instr, tmp_path):
    r = subprocess.run([sys.executable, str(LSC), '--top', 'acc_checked',
                        '--out', str(tmp_path), '--tiles', str(tiles), '--tile-instr', str(instr),
                        str(DESIGNS / 'acc' / 'acc.v'), str(DESIGNS / 'acc' / 'acc_checked.v')],
                       capture_output=True, text=True)
    assert r.returncode == 0, r.stdout + r.stderr
    words = image.read(tmp_path / 'image.hex')
    assert all(len(x) == image.WORD_HEX_DIGITS for x in (tmp_path / 'image.hex').read_text().split())
    s = parse(words)
    assert s['tiles'] == tiles
    assert s["sizes"] == image.sizes_word(tiles, isa.AW, instr, split.XCHG_DEPTH)
    assert [o[0] for o in s['outputs']] == [0] * 5 + [1] * 3          # sum, carry, fail[2:0]
    assert sum(r[0] for r in s['inputs']) == 6                         # rst, en, in[3:0]
    if tiles > 1:
        assert_image_matches_files(words, tmp_path)
    else:
        meta = json.loads((tmp_path / 'map.json').read_text())
        assert s['progs'][0] == [int(x, 16) for x in (tmp_path / 'prog.hex').read_text().split()]
        assert s['ff_base'] == [meta['ff_base']]
        assert s['init'] == [(v, 0, a, nb) for a, nb, v in meta['init']]
        assert s['sum'] == rotl_sum(words[:-1])


# ---- C35: the sizes word ------------------------------------------------------------------------
def test_the_sizes_word_of_the_default_machine_with_2_tiles_is_the_spec_s_example():
    assert image.sizes_word(2, 10, 1024, 1024) == 0x0A0AA002 == image.sizes_word(2)


def test_each_field_of_the_sizes_word_is_where_the_table_puts_it():
    assert image.sizes_word(1024, 14, 1 << 18, 2) == (1024 | 14 << 12 | 18 << 16 | 1 << 24)
    assert image.sizes_word(1, 10, 2, 1 << 18) == (1 | 10 << 12 | 1 << 16 | 18 << 24)
    assert image.sizes_word(3, 12, 4096, 4096) == 0x0C0CC003


def test_a_depth_takes_its_log2_rounded_up():
    for depth, log2 in ((2, 1), (3, 2), (16, 4), (20, 5), (1000, 10), (1024, 10), (1025, 11)):
        assert image.sizes_word(1, 10, depth, depth) == 1 | 10 << 12 | log2 << 16 | log2 << 24


def test_the_image_starts_with_the_mark_and_its_sizes_word():
    cp = split.split(checked_pair(), 2, instr=3)
    words = image.from_split(cp, sizes=image.sizes_word(2, isa.AW, 3, 64))
    assert words[:2] == [0x4C534D32, 2 | 10 << 12 | 2 << 16 | 6 << 24]
    assert parse(words)['tiles'] == 2


# ---- C36: a copy entry is two load words ----------------------------------------------------------
def test_a_copy_entry_gives_its_source_word_then_its_destination_word():
    e = split.Entry(3, (0x3FF, 1), 600, (5, 0))
    assert e.load_words() == (3 << 16 | 0x7FF, 600 << 16 | 5)
    assert e.word() == 3 << 26 | 0x7FF << 15 | (600 & 0xF) << 11 | 5   # xchg.hex keeps 30 bits


def test_the_table_section_holds_two_words_per_entry_in_table_order():
    cp = split.split(checked_pair(), 2, instr=3)
    words = image.from_split(cp)
    at = 2 + sum(1 + 3 * len(p.prog.words) + 1 for p in cp.parts)
    assert words[at] == len(cp.entries) > 0
    assert words[at + 1:at + 1 + 2 * len(cp.entries)] == [w for e in cp.entries for w in e.load_words()]


def test_a_tile_above_15_and_a_field_above_0x7ff_fit_a_row_word_and_an_entry_word():
    assert image.row_word(1, 16, 0x800) == 1 << 31 | 16 << 16 | 0x800
    assert image.row_word(0, 1023, 0xFFFF) == 0x03FFFFFF
    assert split._half(16, 0x800) == 16 << 16 | 0x800
    assert split._half(1023, 0xFFFF) == 0x03FFFFFF
    with pytest.raises(CompileError, match='tile 1024 does not fit the 10 tile bits of a copy entry'):
        split._half(1024, 0)
    with pytest.raises(CompileError, match='row field 0x10000 does not fit the 16 bits of a copy entry'):
        split._half(0, 0x10000)


# ---- C37: the limits of the sizes word -------------------------------------------------------------
def test_depths_up_to_2_to_the_18_and_no_more():
    assert image.sizes_word(1, 10, 1 << 18, 1 << 18) >> 16 & 0x1F == 18
    with pytest.raises(CompileError, match='--tile-instr 262145: the sizes word holds a depth of 2 to 262144'):
        image.sizes_word(1, 10, (1 << 18) + 1, 1024)
    with pytest.raises(CompileError, match='--xchg-depth 262145: the sizes word holds a depth of 2 to 262144'):
        image.sizes_word(1, 10, 1024, (1 << 18) + 1)
    with pytest.raises(CompileError, match='--tile-instr 1: the sizes word holds a depth of 2'):
        image.sizes_word(1, 10, 1, 1024)


def test_tiles_and_aw_outside_their_ranges_are_errors():
    assert image.sizes_word(1024) & 0x7FF == 1024
    for tiles in (0, 1025):
        with pytest.raises(CompileError, match=f'{tiles} tiles: the sizes word holds 1 to 1024'):
            image.sizes_word(tiles)
    for aw in (9, 15):
        with pytest.raises(CompileError, match=f'AW = {aw}: the sizes word holds 10 to 14'):
            image.sizes_word(1, aw)


@pytest.mark.parametrize('flag', ['--tile-instr', '--xchg-depth'])
def test_command_line_refuses_a_depth_above_2_to_the_18_before_it_writes_anything(flag, tmp_path):
    r = subprocess.run([sys.executable, str(LSC), '--top', 'acc_checked',
                        '--out', str(tmp_path / 'out'), flag, str((1 << 18) + 1),
                        str(DESIGNS / 'acc' / 'acc.v'), str(DESIGNS / 'acc' / 'acc_checked.v')],
                       capture_output=True, text=True)
    assert r.returncode == 1
    assert f'lsc: error: {flag} 262145: the sizes word holds a depth of 2 to 262144' in r.stderr
    assert not (tmp_path / 'out').exists()


# ---- C43: the firmware, the RTL and the fault script read the image as image.py writes it -------
SRC = ROOT.parent                                                   # src/
FW_MAIN, FW_H = SRC / 'fw' / 'main.c', SRC / 'fw' / 'lanesim.h'
SYSTEM_PKG = SRC / 'rtl' / 'system_pkg.sv'
FLIP_ENTRY = SRC / 'uvm' / 'system_cluster' / 'flip_entry.py'
SIZES_FIELDS = {'TILES': image.SIZES_TILES, 'AW': image.SIZES_AW, 'PROG': image.SIZES_PROG,
                'XCHG': image.SIZES_XCHG}


def c_define(text, name):
    """The value of `#define <name> 0x...u` or `<n>u` in a C file."""
    return int(re.search(rf'^#define {name}\s+(0x[0-9A-Fa-f]+|\d+)u\b', text, re.M).group(1), 0)


def fw_sizes_field(text, name):
    """(lowest bit, bits) of `#define LS_SZ_<name>(s) (((s) >> shift) & mask)` in lanesim.h."""
    body = re.search(rf'^#define LS_SZ_{name}\(s\)\s+(.*)$', text, re.M).group(1)
    shift = re.search(r'>>\s*(\d+)', body)
    mask = int(re.search(r'&\s*(0x[0-9A-Fa-f]+)u', body).group(1), 16)
    assert mask & (mask + 1) == 0, f'LS_SZ_{name}: {mask:#x} is not a mask of low bits'
    return (int(shift.group(1)) if shift else 0, mask.bit_length())


def test_the_firmware_takes_the_mark_and_the_row_limits_image_py_checks():
    main = FW_MAIN.read_text()
    assert c_define(main, 'LS_MARK') == image.MARK
    assert c_define(main, 'LS_MAX_IN') == image.MAX_IN_ROWS
    assert c_define(main, 'LS_MAX_OUT') == image.MAX_OUT_ROWS


def test_the_firmware_the_rtl_and_flip_entry_read_the_sizes_word_as_image_py_writes_it():
    """LS_SZ_* in lanesim.h, SZ_* in system_pkg.sv and SIZES_TILES_MASK in flip_entry.py against
    image.SIZES_*, and a sizes word from image.sizes_word() read back field by field. Any one file
    changing alone makes this fail."""
    h, pkg = FW_H.read_text(), SYSTEM_PKG.read_text()
    assert {n: fw_sizes_field(h, n) for n in SIZES_FIELDS} == SIZES_FIELDS
    depths = sum(((1 << w) - 1) << lo for lo, w in (image.SIZES_PROG, image.SIZES_XCHG))
    assert c_define(h, 'LS_SZ_DEPTHS') == depths
    rtl = {'TILES': (int(localparam(pkg, 'SZ_TILES')), int(localparam(pkg, 'SZ_TILES_W'))),
           'AW': (int(localparam(pkg, 'SZ_AW')), int(localparam(pkg, 'SZ_AW_W'))),
           'PROG': (int(localparam(pkg, 'SZ_PROG')), int(localparam(pkg, 'SZ_LOG_W'))),
           'XCHG': (int(localparam(pkg, 'SZ_XCHG')), int(localparam(pkg, 'SZ_LOG_W')))}
    assert rtl == SIZES_FIELDS
    assert int(localparam(pkg, 'SZ_W')) == image.WORD_BITS
    assert FLIP_ENTRY.exists(), f'{FLIP_ENTRY} moved: point C43 at its new place'
    mask = int(re.search(r'^SIZES_TILES_MASK\s*=\s*(0x[0-9A-Fa-f]+|\d+)', FLIP_ENTRY.read_text(),
                         re.M).group(1), 0)
    assert mask == ((1 << image.SIZES_TILES[1]) - 1) << image.SIZES_TILES[0]
    w = image.sizes_word(image.MAX_TILES, image.AW_MAX, 1 << 17, 1 << 18)
    got = {n: (w >> lo) & ((1 << bits) - 1) for n, (lo, bits) in SIZES_FIELDS.items()}
    assert got == {'TILES': image.MAX_TILES, 'AW': image.AW_MAX, 'PROG': 17, 'XCHG': 18}
    assert w & ~sum(((1 << bits) - 1) << lo for lo, bits in SIZES_FIELDS.values()) == 0

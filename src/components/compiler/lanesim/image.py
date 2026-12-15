"""The image: the compiled design as one stream of 32-bit words (src/components/compiler/README.md,
"The image").

The CPU in lanesim takes the image from its input stream and passes it on to the tiles
(src/fw/README.md). The image holds the design only: tile programs, the exchange table, the
starting rows, and the map of input and output rows. No test vectors, no expected values.

    order  words                           content
    1      1                               MARK
    2      1                               the sizes word, the layout of SIZES (sizes_word)
    3      per tile: 1 + 3 x n + 1         n; each instruction as bits 31:0, 63:32, 95:64; ff_base
    4      1 + 2 x entries                 each entry as its source word, then its destination word
    5      1 + rows                        starting rows   value in 31, tile in 25:16, field in 15:0
    6      1 + rows                        input rows      first in 31, tile, field
    7      1 + rows                        output rows     check in 31, tile, field
    8      1                               checksum() of every word before it

It knows the design and the cluster's load kinds as data (the sections come in the order of the
load kinds: programs and first flip-flop rows, then the table), not the hostlink's command format.
"""
import os

from . import isa
from .netlist import CompileError

MARK = 0x4C534D32            # "LSM2": the format's mark and version
WORD_HEX_DIGITS = 8          # image.hex: one 32-bit word per line
WORD_BITS = 32
MASK = 0xFFFFFFFF
INSTR_WORDS = 3              # an instruction: bits 31:0, 63:32, 95:64
# A row word: the flag in 31, the tile in 25:16, the row field in 15:0.
FLAG_SHIFT = 31              # value, first, check
TILE_SHIFT = 16
ROW_TILE_BITS = 10
FIELD_BITS = 16
# The sizes word, in the layout of the hostlink's SIZES register: (lowest bit, bits) of each field.
SIZES_TILES = (0, 11)        # tiles, 1 to MAX_TILES
SIZES_AW = (12, 4)           # row address bits, AW_MIN to AW_MAX
SIZES_PROG = (16, 5)         # log2 of the program depth, 1 to MAX_LOG2
SIZES_XCHG = (24, 5)         # log2 of the copy table depth, 1 to MAX_LOG2
MAX_TILES = 1024
AW_MIN, AW_MAX = 10, 14
MAX_LOG2 = 18
# The firmware's limits (src/fw/main.c): it keeps the input and the output rows in RAM.
MAX_IN_ROWS = 256            # LS_MAX_IN
MAX_OUT_ROWS = 256           # LS_MAX_OUT

# The sections, as the table in the README has them: (order, words).
LAYOUT = [
    (1, '1'),
    (2, '1'),
    (3, 'Per tile: 1 + 3 x n + 1'),
    (4, '1 + 2 x entries'),
    (5, '1 + rows'),
    (6, '1 + rows'),
    (7, '1 + rows'),
    (8, '1'),
]


def checksum(words, s=0):
    """The firmware's sum (src/fw/README.md): s = (s << 5) + (s >> 27) + w, 32 bits."""
    for w in words:
        s = (((s << 5) & MASK) + (s >> 27) + (w & MASK)) & MASK
    return s


def log2_up(n):
    """The log2 of n, rounded up: the address bits a memory of n words needs."""
    return (n - 1).bit_length()


def sizes_word(tiles, aw=None, prog_depth=None, xchg_depth=None):
    """The sizes word: tiles in 10:0, aw in 15:12, the log2 of the two depths, rounded up, in 20:16
    and 28:24. The defaults follow isa's AW: AW, a program and a table as deep as the rows
    (DEFAULT_PROG_DEPTH in tile_pkg, DEFAULT_XCHG_DEPTH in cluster_pkg). Raises CompileError
    for a value outside its range."""
    aw = isa.AW if aw is None else aw
    prog_depth = isa.ROWS if prog_depth is None else prog_depth
    xchg_depth = isa.ROWS if xchg_depth is None else xchg_depth
    if not 1 <= tiles <= MAX_TILES:
        raise CompileError(f'{tiles} tiles: the sizes word holds 1 to {MAX_TILES}')
    if not AW_MIN <= aw <= AW_MAX:
        raise CompileError(f'AW = {aw}: the sizes word holds {AW_MIN} to {AW_MAX}')
    w = (tiles << SIZES_TILES[0]) | (aw << SIZES_AW[0])
    for flag, depth, (shift, _) in (('--tile-instr', prog_depth, SIZES_PROG),
                                    ('--xchg-depth', xchg_depth, SIZES_XCHG)):
        if not 1 <= log2_up(depth) <= MAX_LOG2:
            raise CompileError(f'{flag} {depth}: the sizes word holds a depth of 2 to '
                               f'{1 << MAX_LOG2}')
        w |= log2_up(depth) << shift
    return w


def check_aw_flag(aw):
    """The range check of --aw in lsc.py, scale.py and docgen.py: raises CompileError for an AW
    the sizes word does not hold."""
    if not AW_MIN <= aw <= AW_MAX:
        raise CompileError(f'--aw {aw}: the sizes word holds {AW_MIN} to {AW_MAX}')


def row_word(flag, tile, field):
    """flag in 31, tile in 25:16, the row field (an int, isa.field()) in 15:0."""
    if not 0 <= tile < 1 << ROW_TILE_BITS:
        raise CompileError(f'tile {tile} does not fit the {ROW_TILE_BITS} tile bits of a row word '
                           f'(0 to {(1 << ROW_TILE_BITS) - 1})')
    if not 0 <= field < 1 << FIELD_BITS:
        raise CompileError(f'row field {field:#x} does not fit the {FIELD_BITS} field bits of a '
                           f'row word')
    assert flag in (0, 1)
    return (flag << FLAG_SHIFT) | (tile << TILE_SHIFT) | field


def build(programs, entries, init, inputs, outputs, sizes):
    """The image's words.

    programs  [(instruction words, ff_base)] per tile
    entries   exchange entries, each (source word, destination word): split.Entry.load_words()
    init      [(tile, field, value)]: starting rows
    inputs    [[(tile, field), ...] per input bit]: the rows of each input bit
    outputs   [(tile, field, is_check)] per output bit
    sizes     the sizes word (sizes_word); its tiles must be len(programs)

    Raises CompileError if the input rows or the output rows are more than the firmware keeps.
    """
    n_in = sum(len(where) for where in inputs)
    if n_in > MAX_IN_ROWS:
        raise CompileError(f'design needs {n_in} input rows; the firmware keeps {MAX_IN_ROWS}')
    if len(outputs) > MAX_OUT_ROWS:
        raise CompileError(f'design needs {len(outputs)} output rows; the firmware keeps '
                           f'{MAX_OUT_ROWS}')
    assert sizes >> SIZES_TILES[0] & ((1 << SIZES_TILES[1]) - 1) == len(programs)
    w = [MARK, sizes]
    for instr, ff_base in programs:
        w.append(len(instr))
        for i in instr:
            w += [(i >> (WORD_BITS * k)) & MASK for k in range(INSTR_WORDS)]
        w.append(ff_base)
    w.append(len(entries))
    for src, dst in entries:
        w += [src, dst]
    w.append(len(init))
    w += [row_word(v, t, isa.field(*f)) for t, f, v in init]
    rows = [row_word(int(k == 0), t, isa.field(*f)) for where in inputs for k, (t, f) in enumerate(where)]
    w.append(len(rows))
    w += rows
    w.append(len(outputs))
    w += [row_word(int(c), t, isa.field(*f)) for t, f, c in outputs]
    w.append(checksum(w))
    return w


def from_split(cp, sizes=None):
    """The image of a design split over tiles (split.ClusterProgram). sizes: the sizes word; by
    default the default machine's with cp.tiles tiles."""
    return build(programs=[(p.prog.words, p.prog.ff_base) for p in cp.parts],
                 entries=[e.load_words() for e in cp.entries],
                 init=[(t, f, v) for (t, f), v in cp.init],
                 inputs=[where for _, bits in cp.inputs for where in bits],
                 outputs=[(t, f, name.startswith('fail')) for name, fs in cp.outputs for t, f in fs],
                 sizes=sizes_word(cp.tiles) if sizes is None else sizes)


def from_program(prog, sizes=None):
    """The image of a single-tile program (compile.Program): 1 tile, no exchange entries. sizes:
    the sizes word; by default the default machine's with 1 tile."""
    return build(programs=[(prog.words, prog.ff_base)],
                 entries=[],
                 init=[(0, f, v) for f, v in prog.init],
                 inputs=[[(0, f)] for _, fs in prog.inputs for f in fs],
                 outputs=[(0, f, name.startswith('fail')) for name, fs in prog.outputs for f in fs],
                 sizes=sizes_word(1) if sizes is None else sizes)


def write(words, out_dir):
    path = os.path.join(out_dir, 'image.hex')
    with open(path, 'w') as f:
        for w in words:
            f.write(f'{w:0{WORD_HEX_DIGITS}x}\n')
    return path


def read(path):
    with open(path) as f:
        return [int(line, 16) for line in f if line.strip()]

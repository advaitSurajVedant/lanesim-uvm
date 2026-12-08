"""The image: the compiled design as one stream of 32-bit words (src/components/compiler/README.md,
"The image").

The CPU in lanesim takes the image from its input stream and passes it on to the tiles
(src/fw/README.md). The image holds the design only: tile programs, the exchange table, the
starting rows, and the map of input and output rows. No test vectors, no expected values.

    order  words                           content
    1      1                               MARK
    2      1                               tiles T
    3      per tile: 1 + 3 x n + 1         n; each instruction as bits 31:0, 63:32, 74:64; ff_base
    4      1 + entries                     the exchange entries
    5      1 + rows                        starting rows   {value, 16'b0, tile[3:0], field[10:0]}
    6      1 + rows                        input rows      {first, 16'b0, tile[3:0], field[10:0]}
    7      1 + rows                        output rows     {check, 16'b0, tile[3:0], field[10:0]}
    8      1                               checksum() of every word before it

It knows the design and the cluster's load kinds as data (the sections come in the order of the
load kinds: programs and first flip-flop rows, then the table), not the hostlink's command format.
"""
import os

from . import isa
from .netlist import CompileError

MARK = 0x4C534D31            # "LSM1": the format's mark and version
WORD_HEX_DIGITS = 8          # image.hex: one 32-bit word per line
MASK = 0xFFFFFFFF
TILE_SHIFT = isa.RW          # a row word: tile[3:0] above the 11-bit field
TILE_BITS = 4                # the row word's tile field; split.TILE_BITS, a test compares them
# The firmware's limits (src/fw/main.c): it keeps the input and the output rows in RAM.
MAX_IN_ROWS = 256            # LS_MAX_IN
MAX_OUT_ROWS = 256           # LS_MAX_OUT
FLAG_SHIFT = 31              # value, first, check

# The sections, as the table in the README has them: (order, words).
LAYOUT = [
    (1, '1'),
    (2, '1'),
    (3, 'per tile: 1 + 3 x instructions + 1'),
    (4, '1 + entries'),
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


def row_word(flag, tile, f):
    """{flag, 16'b0, tile[3:0], field[10:0]} for a row field f = (addr, nb)."""
    if not 0 <= tile < 1 << TILE_BITS:
        raise CompileError(f'tile {tile} does not fit the {TILE_BITS} tile bits of a row word '
                           f'(0 to {(1 << TILE_BITS) - 1})')
    assert flag in (0, 1)
    return (flag << FLAG_SHIFT) | (tile << TILE_SHIFT) | isa.field(*f)


def build(programs, entries, init, inputs, outputs):
    """The image's words.

    programs  [(instruction words, ff_base)] per tile
    entries   exchange entries, 30-bit words
    init      [(tile, field, value)]: starting rows
    inputs    [[(tile, field), ...] per input bit]: the rows of each input bit
    outputs   [(tile, field, is_check)] per output bit

    Raises CompileError if the input rows or the output rows are more than the firmware keeps.
    """
    n_in = sum(len(where) for where in inputs)
    if n_in > MAX_IN_ROWS:
        raise CompileError(f'design needs {n_in} input rows; the firmware keeps {MAX_IN_ROWS}')
    if len(outputs) > MAX_OUT_ROWS:
        raise CompileError(f'design needs {len(outputs)} output rows; the firmware keeps '
                           f'{MAX_OUT_ROWS}')
    w = [MARK, len(programs)]
    for instr, ff_base in programs:
        w.append(len(instr))
        for i in instr:
            w += [i & MASK, (i >> 32) & MASK, (i >> 64) & ((1 << (isa.IW - 64)) - 1)]
        w.append(ff_base)
    w.append(len(entries))
    w += list(entries)
    w.append(len(init))
    w += [row_word(v, t, f) for t, f, v in init]
    rows = [row_word(int(k == 0), t, f) for where in inputs for k, (t, f) in enumerate(where)]
    w.append(len(rows))
    w += rows
    w.append(len(outputs))
    w += [row_word(int(c), t, f) for t, f, c in outputs]
    w.append(checksum(w))
    return w


def from_split(cp):
    """The image of a design split over tiles (split.ClusterProgram)."""
    return build(programs=[(p.prog.words, p.prog.ff_base) for p in cp.parts],
                 entries=[e.word() for e in cp.entries],
                 init=[(t, f, v) for (t, f), v in cp.init],
                 inputs=[where for _, bits in cp.inputs for where in bits],
                 outputs=[(t, f, name.startswith('fail')) for name, fs in cp.outputs for t, f in fs])


def from_program(prog):
    """The image of a single-tile program (compile.Program): T = 1, no exchange entries."""
    return build(programs=[(prog.words, prog.ff_base)],
                 entries=[],
                 init=[(0, f, v) for f, v in prog.init],
                 inputs=[[(0, f)] for _, fs in prog.inputs for f in fs],
                 outputs=[(0, f, name.startswith('fail')) for name, fs in prog.outputs for f in fs])


def write(words, out_dir):
    path = os.path.join(out_dir, 'image.hex')
    with open(path, 'w') as f:
        for w in words:
            f.write(f'{w:0{WORD_HEX_DIGITS}x}\n')
    return path


def read(path):
    with open(path) as f:
        return [int(line, 16) for line in f if line.strip()]

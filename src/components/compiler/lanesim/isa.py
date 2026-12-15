"""The tile's instruction format, as the compiler writes it. src/components/tile/README.md defines it and
src/components/tile/rtl/tile_pkg.sv implements it; tests/test_isa.py checks this file against that package.

At the default AW of 10 (every row field is RW = AW + 1 bits):

    [74:71] op | [70:55] tt | [54:44] src3 | [43:33] src2 | [32:22] src1 | [21:11] src0 | [10:0] dst

A row field is {nb, addr}: addr picks one of 2**AW rows; nb = 1 means "a flip-flop's next value"
and only matters at or above ff_base.

The four sizes (AW, ROWS, RW, IW) and the digits of a prog.hex line follow one AW, the machine's
row address bits. set_aw() chooses it once, before a design is compiled (lsc.py --aw); until then
it is DEFAULT_AW, the tile's default. Every other module reads the sizes from here when it runs.
"""

DEFAULT_AW = 10          # tile_pkg's AW when the build does not set LANESIM_AW

AW = ROWS = RW = IW = WORD_HEX_DIGITS = None     # set by set_aw()


def set_aw(aw):
    """Choose the row address bits for everything compiled from now on."""
    global AW, ROWS, RW, IW, WORD_HEX_DIGITS
    assert aw >= 3, 'a row address holds the memory bank in bits 2:1'
    AW = aw
    ROWS = 1 << AW               # rows in one tile: 1,024 at AW = 10
    RW = AW + 1                  # row field bits: {nb, addr}
    IW = 4 + 16 + 5 * RW         # instruction bits: 75 at AW = 10
    WORD_HEX_DIGITS = 2 * ((IW + 7) // 8)   # prog.hex: whole bytes, 20 hex digits at AW = 10


set_aw(DEFAULT_AW)

OP_NOP, OP_LUT, OP_EDGE = 0x0, 0x1, 0x2
OP_NAMES = {OP_NOP: 'NOP', OP_LUT: 'LUT', OP_EDGE: 'EDGE'}

TT_BUF = 0xAAAA          # y = src0: copies one row into another


def field(addr, nb=0):
    """Pack a row field {nb, addr}."""
    assert 0 <= addr < ROWS and nb in (0, 1)
    return (nb << AW) | addr


def unfield(f):
    """Split a row field into (addr, nb)."""
    return f & (ROWS - 1), (f >> AW) & 1


def encode(op, tt=0, srcs=((0, 0),) * 4, dst=(0, 0)):
    """Build one instruction word. srcs and dst are (addr, nb) pairs; srcs[0] is src0."""
    srcs = list(srcs) + [(0, 0)] * (4 - len(srcs))
    word = op
    word = (word << 16) | (tt & 0xFFFF)
    for s in reversed(srcs):          # src3 goes in first, so src0 lands just above dst
        word = (word << RW) | field(*s)
    return (word << RW) | field(*dst)


def decode(word):
    """Return (op, tt, [src0..src3 as (addr, nb)], dst as (addr, nb))."""
    dst = unfield(word & ((1 << RW) - 1))
    srcs = [unfield((word >> (RW * (i + 1))) & ((1 << RW) - 1)) for i in range(4)]
    tt = (word >> (5 * RW)) & 0xFFFF
    op = (word >> (5 * RW + 16)) & 0xF
    return op, tt, srcs, dst


def lut_eval(tt, ins, mask):
    """Evaluate a 4-input LUT on bit-sliced values: bit i of every int is lane i.

    For each of the 16 table entries that is 1, AND together the 4 inputs (or their complements)
    that select that entry; OR the results. This is exactly table[{a3, a2, a1, a0}] per lane.
    """
    ins = list(ins) + [0] * (4 - len(ins))
    y = 0
    for idx in range(16):
        if (tt >> idx) & 1:
            term = mask
            for k in range(4):
                term &= ins[k] if (idx >> k) & 1 else ~ins[k]
            y |= term
    return y & mask

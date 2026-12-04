# The tile's instruction set and host port

This is the contract between the compiler (`../compiler/`), the tiles (`uvm/ref/lanesim_tile_v0.sv`, `uvm/ref/lanesim_tile_v1.sv`)
and the testbench (`uvm/`). The single source of truth in code is `rtl/lanesim_pkg.sv`, mirrored
by `../compiler/lanesim/isa.py`.

## Rows and lanes

The tile's state memory has **1,024 rows of 64 bits**. Each row holds one signal bit of the
design being simulated, and **bit i of every row belongs to test i** (lane i). One instruction
reads whole rows and writes a whole row, so it does the same thing for all 64 tests in one clock.

```
            lane 63 ............ lane 2  lane 1  lane 0
row 2  rst     0                   0       1       0
row 3  en      1                   1       0       1
row 4  in[0]   1                   0       1       1
...
```

## Instruction format (75 bits)

```
 74   71 70            55 54     44 43     33 32     22 21     11 10      0
+-------+----------------+---------+---------+---------+---------+---------+
|  op   |   tt (table)   |  src3   |  src2   |  src1   |  src0   |   dst   |
+-------+----------------+---------+---------+---------+---------+---------+
   4            16           11        11        11        11        11
```

Every row field (`src0..src3`, `dst`) is 11 bits: `{nb, addr[9:0]}`.

| op | Name | What it does |
|---|---|---|
| `0x0` | NOP | Nothing; fills a slot |
| `0x1` | LUT | `row[dst] = tt[{src3, src2, src1, src0}]`, separately in every lane |
| `0x2` | EDGE | End of one simulated clock cycle: flip `bank`, stop, pulse `done` |
| `0x3`-`0x5` | | Reserved for TRACE, SEND, RECV in later tiles |

`tt` is the LUT's truth table: bit *k* is the output when the four inputs, read as a number
with `src0` as the lowest bit, equal *k*. A LUT with fewer than 4 inputs points the spare
sources at row 0, which always holds 0. The compiler's copy instruction is a LUT with
`tt = 0xAAAA`, which is just `y = src0`.

## Flip-flops: the next bank

A design's flip-flops all update at the same instant, but the tile computes one LUT at a time.
If a LUT wrote a flip-flop's new value straight into its row, any later LUT in the same cycle
would read the new value instead of the old one. So every flip-flop gets **two rows**: one for
its current value Q and one for its next value D.

Rows at or above `ff_base` (from the compiler's map; always even) come in pairs `{2k, 2k+1}`.
A 1-bit register `bank` decides which row of each pair is current:

```
phys = {addr[9:1], addr[0] ^ ((addr >= ff_base) & (bank ^ nb))}
```

- A LUT that **reads** a flip-flop uses `nb = 0`: the current value.
- The LUT that **computes** a flip-flop's next value writes it with `nb = 1`.
- EDGE flips `bank`, so every next value becomes the current value with no copying.

Example, the accumulator's `sum[0]` at row pair 28/29:

| | bank | `{nb=0, 28}` (read `sum[0]`) | `{nb=1, 28}` (write next `sum[0]`) |
|---|---|---|---|
| cycle n | 0 | row 28 | row 29 |
| after EDGE, cycle n+1 | 1 | row 29 | row 28 |

The program never changes between cycles; only `bank` does.

## Host port

| Signal | Dir | Meaning |
|---|---|---|
| `cfg_ff_base[9:0]` | in | `ff_base` from the map; hold steady |
| `prog_we`, `prog_addr`, `prog_wdata` | in | Write one instruction (only while idle) |
| `row_we`, `row_addr`, `row_wdata` | in | Write one row by row field `{nb, addr}` (only while idle) |
| `row_re` | in | v1: read the row at `row_addr` (only while idle) |
| `row_rdata` | out | v0: the row at `row_addr`, combinational. v1: the row asked for 2 clocks earlier |
| `row_rvalid` | out | v1: `row_rdata` holds a row asked for with `row_re` (v0 behind `lanesim_tile_v0_sync` has it too) |
| `start` | in | One-clock pulse while idle: run the program from address 0 |
| `busy` | out | Running |
| `done` | out | One-clock pulse when EDGE has executed |
| `error` | out | Sticky: unknown opcode, or the program ran off the end without EDGE |
| `cycles` | out | Simulated cycles completed |

### Using it

Once, after reset:

1. Write the program (`prog.hex`).
2. Write every row listed in the map's `init`: row 0 = all 0s, row 1 = all 1s, and both banks of
   every flip-flop row with its starting value.

Then once per simulated clock cycle:

1. Write the input rows: for input bit *b*, the row in `IN_FIELD[b]`, with bit *i* = lane *i*'s value.
2. Pulse `start`, wait for `done`. This takes one clock per instruction (36 for the accumulator).
3. Read the output rows at `OUT_FIELD[b]`.

### Outputs show the values at the clock edge

The host reads outputs after EDGE, but they must show what a testbench would sample at the
clock edge: values from *before* the flip-flops update. Combinational rows are not touched by
EDGE, so they are read as they are. For an output that lives in a flip-flop row, the map's read
field has `nb` flipped: after EDGE the old current value sits in the "next" row until the next
cycle overwrites it.

# compiler

**Turns a Verilog design into the program the [cluster](../cluster/README.md) runs.**

This page is the specification: what goes in, what comes out, and the steps in between.
What is tested, and how, is in [tests/README.md](tests/README.md).

By default it writes one program for one tile. With `--tiles N` it splits the design over the
cluster's N tiles: a program per tile and an exchange table. The instruction format and the
rules a program must keep are the tile's, defined in the [tile's specification](../tile/README.md).
Mailbox rows and the exchange are the [cluster's](../cluster/README.md). This page only says how
the compiler meets them.

## Interface

![What goes into the compiler and what comes out](docs/img/interface.svg)

```bash
python3 lsc.py --top <module> --out <folder> <file.v> ...
```

### Input

| Input | Meaning |
|---|---|
| Verilog files | The design. Synthesizable, one clock, rising edge |
| `--top` | The top module |
| `--out` | Folder for the output files |
| `--latency N` | Optional. Keep every read at least N slots after the write it needs, with NOPs if nothing else is ready. Default 4, the tile's `MIN_DIST`. The tile that runs the program needs N >= its `MIN_DIST` ([tile](../tile/README.md#read-after-write-distance)) |
| `--check-cycles N` | Optional. Random cycles for the self-check. Default 200. 0 skips it |
| `--aw N` | Optional. The row address bits `AW` of the machine that runs the program, 10 to 14 (the range of the image's sizes word). Default 10. The [tile's format](../tile/README.md#interface) follows it: rows, row field, instruction. The machine decides which `AW` it takes: the firmware refuses an image for another `AW` |
| `--tiles N` | Optional. Tiles in the cluster, 1 to 16. Default 1. See [Splitting over tiles](#splitting-over-tiles) |
| `--tile-rows R`, `--tile-instr I` | Optional. Rows and instructions one tile may use. Default 2^`AW` each, 1,024 at the default. Smaller values force a split, for tests |
| `--xchg-depth D` | Optional. Entries the exchange table holds, the cluster's `XCHG_DEPTH`. Default 2^`AW`, 1,024 at the default |

The compiler refuses, with a message: more than one clock, a combinational loop, a signal with
no driver, a design that needs more rows or instructions than one tile may use (with `--tiles 1`)
or more tiles than `--tiles` (above 1).

It also refuses what the [firmware](../../fw/README.md) would refuse, before it writes any file:

| A design that needs | Message |
|---|---|
| More exchange entries than `--xchg-depth` | `design needs N exchange entries; the table holds D` |
| More than 256 input rows | `design needs N input rows; the firmware keeps 256` |
| More than 256 output rows | `design needs N output rows; the firmware keeps 256` |
| A tile above 1,023 in a row word of the image | `tile T does not fit the 10 tile bits of a row word (0 to 1023)` |
| `--tile-instr` or `--xchg-depth` above 2^18 = 262,144, or below 2 | `--tile-instr D: the sizes word holds a depth of 2 to 262144` (the same for `--xchg-depth`) |

An input row is one per input bit and tile that reads it. An output row is one per output bit.

### Output

| File | For | What it is |
|---|---|---|
| `prog.hex` | The cluster | The program. One instruction per line, address 0 first, in hex digits of whole bytes: 20 at `AW` 10 and 11 (75 and 80 bits), 22 at 12 (85 bits), 24 at 13 and 14 (90 and 95 bits) |
| `image.hex` | The CPU in [`lanesim`](../../rtl/README.md#lanesim) | The [image](#the-image): the whole compiled design as one stream of 32-bit words |
| `design_map_pkg.sv` | The host | The design map as a SystemVerilog package |
| `map.json` | The host | The design map as JSON, with the `AW` it was compiled for (`aw`) |
| `ref_lanes.sv` | Testbenches | 64 copies of the top module, one per lane, to compare the tile against, and every flip-flop of every lane by name ([Flip-flops by name](#flip-flops-by-name)) |
| `prog.lst` | People | The program as a listing: every instruction with the signals it reads and writes |
| `program.json` | Tools | Every instruction and every used row as data. `docgen.py` draws figures from it |
| `netlist.json`, `synth.ys`, `yosys.log`, `stat.txt` | Debugging | What Yosys read and wrote |

### The design map

The design map tells the host which row is which signal.

| Entry | `design_map_pkg.sv` | Meaning |
|---|---|---|
| First flip-flop row | `FF_BASE` | The value for the tile's `cfg_ff_base` |
| Program length | `N_INSTR` | Instructions in `prog.hex` |
| Latency | `LATENCY` | The `--latency` the program was compiled with. Also `latency` in `map.json`. A design-level testbench stops at the start if it is below the tile's `MIN_DIST` |
| Input rows | `IN_FIELD[]` | The row to write for each input bit, every cycle |
| Output rows | `OUT_FIELD[]` | The row to read for each output bit, after the run |
| Starting rows | `INIT_FIELD[]`, `INIT_VALUE[]` | Rows to write once before the first cycle, and their value |
| Names | `in_bit_name()`, `out_bit_name()` | The signal name of each bit, for messages |
| Checks | `out_bit_is_check()` | True for an output whose name starts with `fail`: a 1 means a rule of the design broke |
| Flip-flops | `N_FF`, `FF_TILE[]`, `FF_ROW[]`, `FF_INIT[]`, `FF_CMP[]`, `ff_name()`; `flops` in `map.json` | Every flip-flop of the netlist, in netlist order: its home tile (0 here), the first row of its pair, its starting value, whether `ref_lanes.sv` has it, its name. `N_FF_CMP` counts those it has |
| Mailbox copies | `N_MBOX`, `MBOX_FF[]`, `MBOX_TILE[]`, `MBOX_ROW[]`; `mailboxes` in `map.json` | None for one tile. With `--tiles`, every mailbox row: the flip-flop it copies, the tile and the row |

### Flip-flops by name

A testbench that compares a tile's flip-flop rows with the original RTL needs both sides by name.
The map lists every flip-flop of the netlist (name, home tile, row, starting value) and every
mailbox copy (flip-flop, tile, row). `ref_lanes.sv` gives the reference's value of each:

```
wire [N_FF-1:0] ff_vec [LANES];                    // an internal wire, not a port
assign ff_vec[i][k] = u_dut.<name of flip-flop k>;
```

The name is the netlist's name of the flip-flop's output net, with the index the RTL declares
(`[7:4]` and `[0:3]` ranges are turned back into RTL indices). A name gets a reference only if it
is public (does not start with `$`) and is made of identifier characters, dots and `[index]`. Any
other flip-flop gets `ff_vec` = 0 and `FF_CMP` = 0: it is listed as not compared, and the
compiler prints how many. Existing testbenches compile unchanged: `ff_vec` is not a port.

**Limit.** A name Yosys changes does not resolve in the RTL, for example a bit of a packed array
of more than one dimension (`logic [3:0][7:0] m` becomes `m[31]`). Then the testbench build that
compiles `ref_lanes.sv` fails with that name.

**Outputs show the values at the clock edge.** The host reads outputs after the run, but they
must show what a testbench would sample at the edge, before the flip-flops change. So for an
output that lives in a flip-flop row, `OUT_FIELD` points at the row that still holds the old
value.

### Row layout

| Rows | Hold |
|---|---|
| 0 to 7 | Constants. Even rows are all 0, odd rows all 1: one pair in each memory bank |
| 8 to `FF_BASE` - 1 | Inputs and LUT results |
| `FF_BASE` and up | Flip-flops, two rows each. `FF_BASE` is a multiple of 8 |

### The image

The image is the compiled design and nothing else: the tile programs, the exchange table, the
starting rows and the map of input and output rows. No test vectors, no expected values, no
checks added to the design ([README](../../../README.md#two-questions)). The CPU in `lanesim`
takes it word by word from its input stream and passes it on to the tiles
([fw/README.md](../../fw/README.md)). Tested here by `tests/test_image.py` (C25 to C28, C33, C35 to C37) and streamed into
`lanesim` by the machine's tests ([uvm/README.md](../../uvm/README.md#machine-lanesim-lanesim)).
Stage 2 of the machine's tests compares the machine with the RTL
([uvm/README.md](../../uvm/README.md#machine-lanesim-lanesim)).

`image.hex` holds one 32-bit word per line as 8 hex digits, in stream order. The code is
[`lanesim/image.py`](lanesim/image.py). The field positions are fixed and sized for the largest
machine, so the firmware reads every image the same way.

| Order | Words | Content |
|---:|---|---|
| 1 | 1 | `0x4C534D32` (`LSM2`), the format's mark and version |
| 2 | 1 | The sizes word: the sizes the image was compiled for, in the layout of `SIZES` |
| 3 | Per tile: 1 + 3 x n + 1 | n, the instruction count; each instruction as bits 31:0, 63:32, 95:64; the tile's first flip-flop row |
| 4 | 1 + 2 x entries | The exchange entry count; each entry as its source word, then its destination word |
| 5 | 1 + rows | The starting row count; one word per row: value in 31 (1 = every lane 1), tile in 25:16, row field in 15:0 |
| 6 | 1 + rows | The input row count; one word per row to write: first in 31, tile in 25:16, row field in 15:0. Rows of one input bit are together, in input bit order; first = 1 on the first row of each input bit |
| 7 | 1 + rows | The output row count; one word per output bit, in output bit order: check in 31, tile in 25:16, row field in 15:0. Check = 1 for an output named `fail*` |
| 8 | 1 | The sum of every word before it, by the [firmware's sum](../../fw/README.md#the-generator-and-the-sum) |

Bits of a row word that are not named are 0.

**The sizes word** has the layout of the hostlink's
[`SIZES`](../hostlink/README.md#registers) register. The compiler fills it from the tiles of the
split (`--tiles`), its row address bits (`--aw`), and its two depth flags,
`--tile-instr` and `--xchg-depth`, each as its log2 rounded up. The firmware runs an image on a
machine whose `SIZES` has the same tiles and `AW`, and depths at least the image's
([fw/README.md](../../fw/README.md#what-it-does)).

| Bits | Field | Range |
|---|---|---|
| 10:0 | Tiles | 1 to 1,024 |
| 15:12 | `AW` | 10 to 14 |
| 20:16 | log2 of the program depth | 1 to 18 |
| 28:24 | log2 of the copy table depth | 1 to 18 |
| Other | 0 | |

**A copy entry** is the cluster's [load word of a copy entry](../cluster/README.md#loading), as two
32-bit words: the source word, then the destination word, each the row field in 15:0 and the tile
in 25:16. `xchg.hex` keeps the entry as the table holds it (2 x (4 + `RW`) bits, 30 at the default).

The image holds what the design is, as data: words, rows and the cluster's
[load kinds](../cluster/README.md#loading) by their order. It does not hold the hostlink's
command format; the firmware's driver owns that. An input bit that no tile reads has no row, so
the firmware draws no value for it. A single-tile build (`--tiles 1`) writes an image too, with
1 tile in its sizes word and no exchange entries.

## Steps

![The steps inside the compiler](docs/img/steps.svg)

| Step | File | What it does |
|---|---|---|
| 1. Yosys | `lanesim/netlist.py` | Synthesizes the design into 4-input LUTs and plain D flip-flops |
| 2. Rows | `lanesim/compile.py` | Gives every signal a row. A flip-flop gets two |
| 3. Memory banks | `lanesim/compile.py` | Gives every row a memory bank so that no LUT reads two rows of the same one |
| 4. Order | `lanesim/compile.py` | Sorts the LUTs into levels so every LUT runs after the LUTs it reads, then schedules them so every read is at least `--latency` slots after its write, filling gaps with ready LUTs (longest remaining path first) and NOPs only when none is ready |
| 5. Emit | `lanesim/emit.py`, `lanesim/isa.py` | Writes one instruction per LUT, then `EDGE`, and the output files |
| 6. Self-check | `lanesim/model.py` | Runs a model of the program and a model of the netlist on the same random inputs and compares every output |

`lanesim/isa.py` holds the format for one `AW`: its four sizes (`AW`, rows, row field,
instruction width) and the digits of a `prog.hex` line. `lsc.py` sets them from `--aw` before it
reads the design (`isa.set_aw`). Every other module reads them from `isa` when it runs and keeps
no copy, and so does every default that follows `AW`.

### 1. Yosys

| Command | Why |
|---|---|
| `synth -flatten` | Generic synthesis into one flat module |
| `async2sync` | The tile samples at clock edges, so asynchronous resets become synchronous |
| `dffunmap` | Enables and resets become logic. Only plain D flip-flops remain |
| `abc -lut 4` | All logic becomes 4-input LUTs. One LUT becomes one instruction |

### 2. Rows

- A LUT that computes a flip-flop's next value writes straight into that flip-flop's next row.
- A flip-flop whose next value is not computed by a LUT of its own (it takes an input, a
  constant or another flip-flop) gets a **copy**: a 1-input LUT.

### 3. Memory banks

Two rows conflict if one LUT reads both. Giving every row one of 4 banks so that no two
conflicting rows share one is graph coloring with 4 colors. The compiler colors the
most-constrained row first (DSatur). Where that is not enough, the LUT reads a **bank copy**
instead: a 1-input LUT that copies the row into a free bank. Each input of a LUT then goes into
the source slot of its bank, and the truth table is permuted to match. A source slot a LUT does
not use reads its bank's constant 0 row (row 2*k*). No LUT writes a constant row, so an unused
source is never a read too soon.

### 6. Self-check

The check runs before any RTL does. If the rows, the flip-flop pairs, the copies, the order or
the output rows were wrong, it fails first. A second check confirms that every LUT in the
program reads source *k* from memory bank *k*.

## Splitting over tiles

With `--tiles` above 1 the design is split over the [cluster](../cluster/README.md). Only
flip-flop values cross between tiles: a tile that reads a flip-flop of another tile reads its
**mailbox row**, which the exchange fills after every run. Logic two tiles both need is computed
on both. The code is [`lanesim/split.py`](lanesim/split.py).

| Step | What it does |
|---|---|
| Sinks | Every flip-flop and every output bit is a sink: the flip-flops in netlist order, then the output bits, port by port. An output bit that is a flip-flop's Q is not a sink of its own: it belongs to the flip-flop |
| Cones | A sink's cone is every LUT between it and the flip-flops and inputs it reads |
| Fill | A sink goes into the current tile with its whole cone. If that tile's share no longer compiles into `--tile-rows` rows and `--tile-instr` instructions, the next tile starts. Unused tiles get a program of one `EDGE` |
| Mailboxes | A flip-flop a tile reads but does not own becomes an input row of that tile and one exchange entry: from the owner's current row (`nb` = 0) to the mailbox. The mailbox starts with the flip-flop's starting value |
| Per tile | Each tile's share is a netlist of its own (its sinks, their cones, its inputs and mailboxes), compiled and written by the single-tile steps above, unchanged |
| Order | The table is ordered to keep stalls few: the best of two greedy orders and the order the entries come in. Each fills read slots one by one with an entry whose source tile is not being written in that clock |
| Self-check | A model runs every tile's program, then copies every entry, and is compared with the netlist model on random inputs, like step 6. The bank check runs on every tile, and a table check confirms the two table rules |

Every table source is a flip-flop row and every destination a mailbox, which is a plain row. So
no entry reads a row that another writes, and no row is written twice.

| Option | Meaning |
|---|---|
| `--tiles N` | Tiles in the cluster. A design that needs more is refused. Default 1: no split, and every output file is the same as without the option |
| `--tile-rows R`, `--tile-instr I` | Rows and instructions one tile may use. Smaller values force a split, for tests |

### Output with `--tiles` above 1

| File | For | What it is |
|---|---|---|
| `tile<k>/` | Debugging, the cluster | Tile k's files as above: `prog.hex`, `prog.lst`, `map.json`, `program.json`, `design_map_pkg.sv` (tile k's own rows). No `ref_lanes.sv` |
| `xchg.hex` | The cluster | The exchange table. One entry per line, entry 0 first, in hex digits of whole bytes: 8 at `AW` 10 and 11 (30 and 32 bits), 10 at 12 (34 bits). The format is the [cluster's](../cluster/README.md#the-exchange) |
| `cluster_map_pkg.sv` | The host | The cluster map as a SystemVerilog package |
| `map.json` | The host | The cluster map as JSON, with the `AW` (`aw`), every tile's first flip-flop row, length and mailboxes, and the table |
| `ref_lanes.sv` | Testbenches | 64 copies of the top module, as above |
| `image.hex` | The CPU in `lanesim` | The [image](#the-image) of the split design |

### The cluster map

| Entry | `cluster_map_pkg.sv` | Meaning |
|---|---|---|
| Tiles | `TILES` | Tiles the design is split over |
| Latency | `LATENCY` | As in the design map. Also `latency` in `map.json` |
| First flip-flop rows | `FF_BASE[]` | `LOAD_FF_BASE` for each tile |
| Program lengths | `N_INSTR[]`, `LONGEST` | Instructions in each `tile<k>/prog.hex`; the longest |
| Table | `N_XCHG`, `STALLS` | Entries in `xchg.hex`; clocks the exchange waits per run |
| Input rows | `IN_WR_BIT[]`, `IN_WR_TILE[]`, `IN_WR_FIELD[]` | Every row to write each cycle: an input bit read by several tiles is written to each of them |
| Output rows | `OUT_TILE[]`, `OUT_FIELD[]` | The tile and row to read for each output bit after the run: the tile that owns its sink, and the value at the clock edge |
| Starting rows | `INIT_TILE[]`, `INIT_FIELD[]`, `INIT_VALUE[]` | Constants and flip-flops of every tile, and every mailbox |
| Names, checks | `in_bit_name()`, `out_bit_name()`, `out_bit_is_check()`, `IN_<port>_LSB` | As in the design map |
| Flip-flops, mailbox copies | `N_FF`, `FF_TILE[]`, `FF_ROW[]`, `FF_INIT[]`, `FF_CMP[]`, `ff_name()`, `N_MBOX`, `MBOX_FF[]`, `MBOX_TILE[]`, `MBOX_ROW[]` | As in the design map: every flip-flop on the tile that owns it, and every mailbox copy of it on another tile. `flops` and `mailboxes` in `map.json` |

The file also defines `design_map_pkg`, which exports the same names, so `ref_lanes.sv` and the
tile's design-level testbench classes compile unchanged against a split design.

## Run it

```bash
../tools/setup_tools.sh        # once: Yosys into ~/tools
cd ../tile && make compile     # the tile's test design, into src/components/tile/build/acc/
cd ../compiler && python3 -m pytest
python3 scale.py               # how large a design splits over 16 tiles (Limits, Measured size)
python3 lsc.py --aw 12 --top <module> --out <folder> <file.v> ...   # for a machine with AW = 12
```

`scale.py` takes `--aw` too, default 10: the rows and instructions of a tile. `docgen.py` reads the
`AW` from `aw` in `map.json` and refuses a `--aw` that differs; it checks `--aw` as `lsc.py` does.

## Limits

- **One clock.** A design with two clocks is refused.
- **Up to 16 tiles** of 2^`AW` rows and 2^`AW` instructions, 1,024 at the default. A sink whose cone alone does not
  fit one tile is refused.
- **An image is for one tile count and one `AW`.** Compile with `--tiles` equal to the `TILES` of
  the machine that runs the image, and `--tile-instr` and `--xchg-depth` at most its program depth
  and table depth (their log2 rounded up). With `--tiles N` every unused tile gets a program of
  one `EDGE`, so an image for N tiles loads every tile of an N-tile machine. On a machine with
  another tile count or `AW`, or a smaller depth, the firmware ends with code 1, detail 2, before
  it loads anything ([fw/README.md](../../fw/README.md#reports)). A `--tile-instr` below the
  machine's program depth, which forces a split for a test, gives an image that machine runs.
- **The split is greedy.** Tiles fill in netlist order. It does not look for the split with the
  fewest mailboxes or the least logic computed twice.
- **Memory banks are not balanced.** A row takes the lowest-numbered bank that no row read with
  it uses, so a design can run out of rows before the state memory is full.
- **A RAM becomes flip-flops.** Yosys maps every memory to flip-flops and LUTs. A RAM of 16
  words of 4 bits compiles to 68 flip-flops and 131 LUTs in 416 rows (measured 2026-12-06).

### Measured size

N copies of the multiply-accumulate test design (`mac` with 12-bit operands) side by side,
split over 16 tiles. `python3 scale.py --copies 1 2 4 8 12 16`, 2026-12-06. Nothing is simulated.

| Copies | LUTs | Flip-flops | Tiles | LUTs per tile | LUTs run on all tiles | Rows copied per cycle | Clocks per simulated cycle | Split and compile |
|---:|---:|---:|---:|---|---:|---:|---:|---:|
| 1 | 463 | 28 | 1 | 463 | 463 | 0 | 480 | 1.4 s |
| 2 | 927 | 56 | 2 | 435 to 707 | 1,142 | 13 | 737 | 4.4 s |
| 4 | 1,868 | 112 | 4 | 440 to 641 | 2,340 | 35 | 701 | 8.5 s |
| 8 | 3,723 | 224 | 12 | 406 to 737 | 7,077 | 203 | 957 | 23.8 s |
| 12 | 5,575 | 336 | 17 needed | | | | | Refused |
| 16 | 7,442 | 448 | 20 needed | | | | | Refused |

Clocks per simulated cycle are the cluster's [formula](../cluster/README.md#timing): the longest
tile program + rows copied + stalls + 16.

- **Rows fill a tile before instructions do.** The fullest tiles use 998 to 1,022 of 1,024 rows
  for 641 to 737 LUTs.
- **Logic is computed more than once.** Logic that two tiles need runs on both. At 8 copies the
  tiles run 7,077 LUTs for a design of 3,723, 1.9 times.
- **So the largest design of this kind that fits is between 3,723 and 5,575 LUTs**, not
  16 x 1,024 = 16,384.
- **The logic of one flip-flop must fit one tile.** `mac` with 24-bit operands is refused.

# Proposal: sizes as parameters

**State:** approved by the owner on 2026-12-08: D1 to D6 at the end are all answered yes.
Steps 0 and 1 are built and merged (2026-12-08). Step 2 is built on its branch (2026-12-09,
[detail](#step-2-in-detail-software-interface-version-2)) and is merged when D7 to D10 are
answered. Step 3 is built on its branch (2026-12-09,
[detail](#step-3-in-detail-aw-as-a-build-time-choice), [measured](#what-step-3-measured)) and is
merged after step 2, when D11 to D13 are answered. Step 4 is not built. Until step 3 is merged
the sizes stay as the [README](../../README.md#how-large-a-design-fits-today) states them.

## Why

Three sizes are fixed today. Together they stop a design at 3,723 LUTs (measured, 12 of 16 tiles,
`scale.py` in the [compiler](../../src/components/compiler/README.md#measured-size)).

| Size | Today | What it stops |
|---|---|---|
| Tiles | 16: a tile number is 4 bits | A design that needs 17 tiles (5,575 LUTs) is refused |
| Rows in one tile | 1,024: a row address is 10 bits | Rows fill a tile at 641 to 737 LUTs |
| Instructions in one tile | 1,024 | The longest program a tile can hold |
| Rows copied between tiles per cycle | 1,024 entries | 203 are used at 3,723 LUTs |

This proposal turns them into sizes chosen when the machine is built. It does not make the
machine faster and it does not change how a design is split. Those are separate proposals.

## What is fixed today, and where

Every line below was found by reading the code on 2026-12-08 (`main` at `1c878fa`).

| Size | Its constant | Where the same number is written again as a literal |
|---|---|---|
| Tile number, 4 bits | `TW` in `cluster_pkg`. `TILE_W` in `hostlink_pkg` is a second, separate constant | `system.sv` ports (`[3:0]`), the compiler (`TILE_BITS = 4`), the firmware (`& 0xF`), the image's row words, the testbenches |
| Row address, 10 bits. Row field 11 bits. Instruction 75 bits = 4 + 16 + 5 x 11 | `AW`, `RW`, `IW` in `tile_pkg` | The compare with the first flip-flop row: two 5-bit halves looked up in 32-entry tables (`tile_decode`, `tile_state`). Hostlink ports (`[10:0]`, `[9:0]`). `LW = 75` in `cluster_pkg` and `DATA_W = 75` in `hostlink_pkg`. Firmware masks (`0x7FF`, `0x3FF`). The compiler's `isa.py` (a test compares it with `tile_pkg`) |
| Program depth, 1,024 | `PROG_DEPTH`, already a module parameter | The load address is 10 bits in the command, so a deeper program memory cannot be loaded. Firmware and compiler limits |
| Copy table, 1,024 entries | `XCHG_DEPTH`, already a module parameter | 11-bit length counters in the cluster. The same 10-bit load address |
| Command, 93 bits = 2 + 4 + 12 + 75 | `CMD_W` in `hostlink_pkg` | The registers: `CMD2` holds bits 92:64 in 29 of its 32 bits, so 3 are spare. One more row address bit needs 6: 5 in the instruction and 1 in the address |
| Image | | An instruction is 3 words. A copy entry is 1 word (30 bits). A row word is a flag, 4 tile bits and 11 field bits |

About 220 testbench lines hold these numbers as literals (counted with grep, approximate):
hostlink 65, machine 62, system 61, tile 18, cluster 9, tiles + cluster 3.

## The proposal

**1. One home for each size.**

| Size | Home | Range | Default |
|---|---|---|---|
| Row address bits, `AW` | `tile_pkg` | 10 to 14 | 10 |
| Tile number bits, `TW` | `cluster_pkg` | 4 to 10 | 4 |
| Program depth, `PROG_DEPTH` | module parameter, as today | up to 2^18 | 1,024 |
| Copy table depth, `XCHG_DEPTH` | module parameter, as today | up to 2^18 | 1,024 |

Everything else is computed from these: the row field, the instruction width, the load word,
the address and counter widths, the compare tables. The hostlink does not import another
component's package. Its own package computes its widths from the same two build-time
choices, and `system.sv`, where the components meet, stops the build if the packages
disagree.

`AW` stops at 14 because the instruction is then 95 bits: still 3 words in the image and 3
data registers. `TW` stops at 10 (1,024 tiles) because the tile field of the push register
below is 10 bits.

**2. A software interface that does not move with the sizes.** Today the firmware shifts and
masks by numbers that follow the sizes. With fixed field positions, sized for the largest
machine, one firmware binary runs on every configuration.

| Part | Today | Proposed (version 2) |
|---|---|---|
| Registers | `CMD0`, `CMD1`: data 63:0. `CMD2`: op, tile, addr, data 74:64, and the push | `CMD0`, `CMD1`, `CMD2`: data 95:0. New `CMD3`: op in 31:30, tile in 29:20, addr in 19:0, and the push. `STATUS`, `RSP0`, `RSP1` move up by 4 bytes |
| `addr` of a `LOAD` | kind in 11:10, address in 9:0 | kind in 19:18, address in 17:0 |
| `addr` of a `WRITE` or `READ` | row field in 10:0 | row field in 15:0 |
| Copy entry as loaded | 30 bits in one word | Source in data 31:0, destination in data 63:32, each tile in 25:16 and row field in 15:0 |
| Image | Mark `LSM1`. Entry 1 word. Row word: flag, tile 14:11, field 10:0 | Mark `LSM2`. A header word with the sizes it was compiled for. Entry 2 words. Row word: flag in 31, tile in 25:16, field in 15:0 |
| Sizes of the machine | The firmware cannot read them | A read-only register `SIZES`: tiles, `AW`, log2 of the two depths |

The hardware uses only the low bits it needs of each field. The firmware compares the image's
header with `SIZES` and ends with code 1 when the image is for another machine (another tile
count or `AW`, or a depth above the machine's). That also answers the open question
of the tile count: today an image for another tile count ends with code 3 at step 1, or runs
with a leftover program in an unused tile.

**3. Checks at build time.** None existed. `TILES` above 2^`TW` made tile numbers alias with
no error. Proposed: the build stops when `TILES` exceeds 2^`TW`, when a depth exceeds what its
address field holds, or when `AW` is outside 10 to 14. Built in step 0 (`make size-checks`
in the main directory, [parameters](../../src/rtl/README.md#system-interface)); until step 3
the tile accepts `AW` = 10 only.

**4. The compiler names its target.** Flags for the sizes, written into the image header. It
also checks what only the firmware checked: the copy entries against the table depth, and
the input and output rows against 256. These two checks are built in step 0
(`--xchg-depth`, [compiler](../../src/components/compiler/README.md)).

## What it costs

Estimates from bit counts until built. The commands named measure them.

| `AW` | Rows in one tile | Instruction bits | Row memory | Program memory at the same depth |
|---:|---:|---:|---:|---:|
| 10 | 1,024 | 75 | 66 kbit | 77 kbit |
| 11 | 2,048 | 80 | 131 kbit | 164 kbit |
| 12 | 4,096 | 85 | 262 kbit | 348 kbit |
| 13 | 8,192 | 90 | 524 kbit | 737 kbit |
| 14 | 16,384 | 95 | 1,049 kbit | 1,556 kbit |

| Cost | What is known | How it gets measured |
|---|---|---|
| Memory per LUT of the design | 139 bits today (75 program + 64 row). 159 bits at `AW` 14 | Arithmetic |
| Clock speed of the tile | The compare with the first flip-flop row uses 32-entry tables for two 5-bit halves. At `AW` 11 and 12 the halves are 6 bits and the tables 64 entries. At 13 and 14 it needs wider halves or a third piece. The effect on the clock is not known | `make fmax` in the tile at each `AW` |
| Clock speed with more tiles | The cluster picks one tile's row out of `TILES`. That choice grows with the tile count. Not known above 3 tiles | `make fmax-system-cluster` at 16, 32 and 64 tiles |
| Clocks per simulated cycle | The formula does not change: longest tile program + rows copied + 16. A tile 4 times deeper takes about 4 times the clocks | `scale.py`, then `make perf` |
| Default sizes | No change expected in area, clock or clocks per cycle | `make synth`, `make fmax`, `make perf` before and after |

## What a size buys

Estimates, from two measurements of today's split: 5,575 LUTs need 17 tiles of 1,024 rows
(328 LUTs of the design per 1,024 rows, with the logic that runs on more than one tile), and
the fullest tile runs 737 LUTs. How the split behaves on more tiles is not measured. The
memory is the tiles' row and program memories, with a program as deep as the rows.

| Tiles | `AW` | Design LUTs that fit, about | Block RAM bits | Longest tile program, about |
|---:|---:|---:|---:|---:|
| 16 | 10 | 3,723 on 12 of them (measured) | 2.3 Mbit | 737 (measured) |
| 16 | 12 | 21,000 | 9.8 Mbit | 2,900 |
| 64 | 12 | 84,000 | 39 Mbit | 2,900 |
| 64 | 14 | 336,000 | 167 Mbit | 11,800 |
| 96 | 14 | 500,000 | 250 Mbit | 11,800 |

A simulated cycle takes the longest tile program, plus the rows copied between tiles, plus 16
clocks (957 today, of them 203 rows copied).

So the formats stop being the limit. Block RAM and the repeat of logic across tiles become
the limit, and the simulated speed falls with the depth of a tile. The proposals that follow
this one (a split that repeats less logic, a copy of more than one row per clock) decide how
far a given FPGA goes.

## How it gets verified

| Step | Check |
|---|---|
| Default sizes | Every check passes as today. Results are the same except where version 2 changes the registers and the image. Code coverage is closed again under the same three reasons |
| Testbenches | They take the sizes from the packages. No literal of a size stays |
| A second configuration, in the full check only | `AW` 12, `TW` 6, both depths 4,096. Every component's regression. Every planted bug on one seed |
| The top bits | New tests use a tile above 15, a row above 1,023 and a program longer than 1,024. A planted bug that drops the top address bit must be caught |
| A design that does not fit today | 12 copies of `mac12` (5,575 LUTs, 17 tiles needed today) on the whole machine against Verilator, 0 mismatches |
| Build-time checks | A build with `TILES` above 2^`TW` must fail |

## Order of work

Each step is its own branch with its own check before the merge.

| Step | What | Changes behaviour | State |
|---|---|---|---|
| 0 | Fixes the inventory found, sizes unchanged: the widths that follow a size computed in the packages (the hostlink's in its own, checked against the others in `system`), the build-time checks, the compiler's two missing checks | No | Built, 2026-12-08: results, coverage tables and synthesis counts identical before and after |
| 1 | Testbench literals become package constants | No | Built, 2026-12-08: the two default depths are `DEFAULT_PROG_DEPTH` (`tile_pkg`) and `DEFAULT_XCHG_DEPTH` (`cluster_pkg`); results, the compiler's 91 output files, coverage tables and synthesis counts identical before and after |
| 2 | Software interface version 2 at the default sizes: registers, load words, image, firmware, compiler, `SIZES` | Yes: the register offsets and the image | Built on its branch, 2026-12-09, [measured](#what-step-2-measured). Not merged before D7 to D10 are answered |
| 3 | `AW` as a build-time choice. 10 to 12 first. 13 and 14 after the clock is measured | Only in a non-default build | Built on its branch, 2026-12-09, for 10 to 12, [measured](#what-step-3-measured). Not merged before step 2 is merged and D11 to D13 are answered |
| 4 | `TW` up to 10. The second configuration in the full check. The 5,575-LUT design on the machine | Only in a non-default build | Not built |

Found by the same inventory and fixed apart from this proposal on 2026-12-08: the compiler
modelled the copy between tiles with a delay of 3 clocks, the cluster's is 5 since 2026-12-05.
Results were not affected (the cluster waits by itself). The predicted waits and the chosen
order could be. A compiler test now compares its delay with the cluster's package.

## Step 2 in detail: software interface version 2

Built at the default sizes. The tile, the CPU and the hostlink's core (`hostlink`, its command and
its result) do not change. Four places change: the register front-end, the cluster's copy-entry
load word, the image, the firmware.

### Registers (`hostlink_regs`)

| Offset | Name | Read | Write |
|---|---|---|---|
| `0x00` | `CMD0` | Data 31:0 as held | Data 31:0 |
| `0x04` | `CMD1` | Data 63:32 as held | Data 63:32 |
| `0x08` | `CMD2` | Data 95:64 as held | Data 95:64 |
| `0x0C` | `CMD3` | The fields last pushed, in place | Push: op in 31:30, tile in 29:20, addr in 19:0 |
| `0x10` | `STATUS` | As today | Ignored |
| `0x14` | `RSP0` | As today | Ignored |
| `0x18` | `RSP1` | As today | Ignored |
| `0x1C` | `SIZES` | The sizes of this machine | Ignored |

`bus_addr[4:2]` is decoded as today, so all 8 offsets are now in use.

| `CMD3` field | Bits | A `LOAD` | A `WRITE` or `READ` |
|---|---|---|---|
| op | 31:30 | 3 | 0 or 2 |
| tile | 29:20 | tile | tile |
| addr | 19:0 | kind in 19:18, address in 17:0 | row field in 15:0 |

The registers hold and pass on only the low bits the machine uses: `DATA_W` of the data,
`TILE_W` of the tile, `LADDR_W` of the address, `ROWF_W` of the row field. A bit that is not
held reads 0. The command that goes to the hostlink is the hostlink's own, unchanged:

| Command field | From |
|---|---|
| `op` | `CMD3` 31:30 |
| `tile` | The low `TILE_W` bits of `CMD3` 29:20 |
| `addr` of a `LOAD` | `{CMD3 19:18, the low LADDR_W bits of CMD3 17:0}` |
| `addr` of any other op | The low `ROWF_W` bits of `CMD3` 15:0, zero above |
| `data` | The low `DATA_W` bits of `{CMD2, CMD1, CMD0}` |

The field positions are constants of `hostlink_pkg`. The build stops if a width of the machine
does not fit its field (`TILE_W` above 10, `LADDR_W` above 18, `ROWF_W` above 16, `DATA_W`
above 96).

### `SIZES`

A parameter of `hostlink_regs` (32 bits, default 0), returned on a read of `0x1C`. The hostlink
does not know its meaning. `lanesim` sets it; the layout is a function of `system_pkg`.

| Bits | Field | Range |
|---|---|---|
| 10:0 | Tiles | 1 to 1,024 |
| 15:12 | `AW` | 10 to 14 |
| 20:16 | log2 of the program depth | 1 to 18 |
| 28:24 | log2 of the copy table depth | 1 to 18 |
| Other | 0 | |

The default machine with 2 tiles reads `0x0A0A_A002`. `lanesim` stops the build when a depth is
not a power of two (the register holds a log2). `system` and the components keep their ranges.

### The cluster's load word for a copy entry

| `load_wdata` bits | Field |
|---|---|
| 15:0 | Source row field (low `RW` bits used) |
| 25:16 | Source tile (low `TW` bits used) |
| 47:32 | Destination row field |
| 57:48 | Destination tile |

The table keeps its 30 bits per entry. The other three load kinds do not change (their values
are in the low bits). The positions are constants of `cluster_pkg`, with a build-time check
that `RW` and `TW` fit.

### The image

| Order | Words | Content |
|---:|---|---|
| 1 | 1 | The mark `LSM2` (`0x4C534D32`) |
| 2 | 1 | The sizes it was compiled for, in the layout of `SIZES` |
| 3 | Per tile: 1 + 3 x n + 1 | n; each instruction as bits 31:0, 63:32, 95:64; the first flip-flop row |
| 4 | 1 + 2 x entries | Each copy entry as its source word, then its destination word |
| 5 | 1 + rows | Starting rows: value in 31, tile in 25:16, row field in 15:0 |
| 6 | 1 + rows | Input rows: first in 31, tile, row field |
| 7 | 1 + rows | Output rows: check in 31, tile, row field |
| 8 | 1 | The sum of every word before it |

The word with the tile count is gone: the sizes word holds it. The compiler fills the sizes
word from the tiles of the split, its `AW`, and its two depth flags (the log2, rounded up). The
tiles and `AW` say which machine the image is for. The two depths say what it needs at most.

### The firmware

One binary for every configuration. It reads `SIZES` once. It accepts an image whose tile
count and `AW` equal the machine's and whose two depths are at most the machine's. Any other
image ends with code 1, detail 2, before the first `LOAD` (today detail 2 is a bad tile count).
Its limits on the image (tiles, instructions, copy entries, starting rows) come from `SIZES`.
The 256 input rows and 256 output rows it keeps in RAM stay.

| Command | Stores today | Stores in version 2 |
|---|---:|---:|
| `LOAD` of an instruction | 3 | 4 |
| `LOAD` of a copy entry | 3 | 3 |
| `LOAD` of a first flip-flop row or a length | 3 | 2 |
| `WRITE` | 3 | 3 |
| `RUN`, `READ` | 2, 1 | 2, 1 |

### What is verified

| Check | How |
|---|---|
| The mapping of every `CMD3` field for every op | The register tests: the command the monitor saw on the hostlink's side against the stores the bus monitor saw |
| A planted bug in the new mapping | New: the address of every command is taken in the `LOAD` form. The register tests must catch it. It is the hostlink's bug: the machine's tests plant only the top level's wiring bugs, as today |
| `SIZES` | A register test reads a non-zero parameter value. Machine tests load an image whose sizes word has another tile count, another `AW`, a deeper program or a deeper table: each ends with code 1, detail 2, with nothing loaded. The other machine tests load images compiled for a smaller program depth than the machine's, and they run |
| The copy-entry word | The cluster's tests and the top-level tests load every entry in the new form |
| Everything else | Every check passes as before. Code coverage is closed again under the same three reasons. Every planted bug is caught |

### What step 2 measured

Branch `feature/sizes-step2`, 2026-12-09, against `main` before it (version 1), the same machine.

| What | Version 1 | Version 2 | Command |
|---|---:|---:|---|
| `hostlink_regs`, LUTs | 107 | 106 | `make synth` in the hostlink |
| `lanesim`, 2 tiles, LUTs | 4,591 | 4,608 | `make synth` |
| Firmware, text | 1,976 bytes | 2,156 bytes | `make fw` |
| Image of `acc2` | 224 words | 239 words | `make ls-images` |
| Image of `mac4` | 5,190 words | 5,254 words | `make ls-images` |
| Host clocks to `done`, `acc2`, `ls_smoke_test` | 52,432 | 50,344 | `make ls-regress`, seed 1 |
| Host clocks to `done`, `mac4`, `ls_smoke_test` | 473,999 | 445,185 | `make ls-regress`, seed 1 |
| Host clocks to `done`, `mac4`, `ls_run_test` at 64 steps | 1,847,141 | 1,777,593 | `make ls-long`, seed 1 |
| Cluster clocks per simulated cycle, `RUN` of 1 per step, `acc2` | 3,542 | 3,430 | `make ls-perf LS_DESIGN=acc2` |
| Same, `mac4` | 20,588 | 19,804 | `make ls-perf LS_DESIGN=mac4` |
| The compiler's other 87 output files | | Byte-identical | `sha256sum` of `build/acc2`, `acc3`, `accbug2`, `mac4` |

The check of the branch, 2026-12-09: the default level on seeds 1 and 2 passed 15 of 15 steps
each. `make ls-long` passed 4 of 4. Code coverage is closed in every component and at the top
level, where the table is the one of before (3,871 points hit and 211 excluded of 4,082). Every
planted bug is caught: 5 in the cluster, 14 in the hostlink (the new one by all 7 register
tests), 4 in the tile, 10 at the top level.

## Step 3 in detail: `AW` as a build-time choice

The row address width becomes a choice of the build. The default stays 10 and nothing at the
default changes. The firmware does not change at all: the same binary must run on a machine
with `AW` 10 and on one with `AW` 12. That is what step 2 was for.

### How a build chooses it

| What | How |
|---|---|
| The choice | One macro, `LANESIM_AW`, default 10. `tile_pkg::AW` and `hostlink_pkg::ROW_AW` take it. No other file reads the macro |
| From the command line | `make AW=12 <target>` in every Makefile. It passes the macro to Verilator and to Yosys |
| Build folders | A build with another `AW` goes to `build/aw<n>/`. The default keeps today's paths, so no documented path or number moves |
| Range | The tile's build-time check allows 10 to 12 after this step. 13 and 14 stay refused until their clock is measured and the owner decides |
| Measuring 13 and 14 | `make synth` and `make fmax` of the tile pass a second macro, `LANESIM_AW_TRIAL`, which lets the tile build at 13 and 14. No simulation target passes it, so no testbench and no machine can be built there |

### What follows `AW` (computed in the packages since step 0)

| `AW` | Rows | Row field | Instruction | Command | Copy entry | Default depths |
|---:|---:|---:|---:|---:|---:|---:|
| 10 | 1,024 | 11 | 75 | 93 | 30 | 1,024 |
| 11 | 2,048 | 12 | 80 | 99 | 32 | 2,048 |
| 12 | 4,096 | 13 | 85 | 105 | 34 | 4,096 |

### The tile

| Part | Today | Step 3 |
|---|---|---|
| Compare with the first flip-flop row | Two 5-bit halves, three 32-entry tables | Low half `AW / 2` bits (rounded down), high half the rest, tables of 2^half entries. 10: 5 + 5 as today. 11: 5 + 6. 12: 6 + 6 |
| State memory | 4 memories of 2^(`AW` - 2) rows, already computed | No change in the code |
| Program memory | `PROG_DEPTH`, default the rows | No change in the code |

At `AW` 10 the generated logic must be the same: synthesis counts and every result identical
before and after.

### The compiler

| Part | Step 3 |
|---|---|
| Flag | `--aw N`, 10 to 14 (the range of the image's sizes word), default 10. The machine decides what it accepts: an image for another `AW` ends with code 1, detail 2 |
| `isa.py` | Its four sizes follow the chosen `AW`, set once before a design is compiled. No module keeps a copy |
| Defaults that follow | `--tile-rows`, `--tile-instr` and `--xchg-depth` default to 2^`AW` |
| `prog.hex` | Hex digits per line follow the instruction width, in whole bytes: 20 at `AW` 10 and 11, 22 at 12 |
| `xchg.hex` | Hex digits per line follow the copy entry's width, in whole bytes: 8 at `AW` 10 and 11 (30 and 32 bits), 10 at 12 (34 bits, which 8 digits do not hold) |
| At the default | Every output file byte-identical before and after |

### The testbenches

| Part | Step 3 |
|---|---|
| Sizes | From the packages (step 1). Whatever still assumes 10 (a file reader's word width, a bin's range) follows the package |
| Top bits | Tests reach them at every `AW`: a row in the upper half and the last row, a first flip-flop row in the upper half, a program longer than half its depth. Covergroup bins say so, written from the package constants |
| The compare's halves | A covergroup crosses the high half (below, equal, above the first flip-flop row's) with the low half (below, at or above) |
| New planted bug in the tile | The top bit of a row's address is dropped on the way to the state memory. Caught at `AW` 10 and at 12 |
| A design that needs the size | New: `mac12x6`, 6 copies of `mac12` side by side (2,803 LUTs, 168 flip-flops; the kind of design `scale.py` builds). At `AW` 12 it runs on a machine of 2 tiles with nothing forced: the compiler fills tile 0 to 4,086 of its 4,096 rows and puts the rest on tile 1 (`scale.py --aw 12 --tiles 2 --copies 6`, 2026-12-09). Against Verilator, 0 mismatches. Corrected on 2026-12-09: this row named `mac4` on 1 and 2 tiles first. `mac12` is 463 LUTs and fits one tile at any `AW` (`mac4` splits it with `--tile-rows 570`), so its rows never reach the top address bits; and the machine's testbench is built for 2 tiles or more |

### What the check of step 3 runs

| Configuration | What | Must hold |
|---|---|---|
| `AW` 10 | Everything as today | Results, the compiler's output files, coverage tables and synthesis counts identical before and after, apart from the new tests and the new planted bug |
| `AW` 12 | Every component's regression and the top level's, seeds 1 and 2. Every planted bug, seed 1. The covergroups at 100 % in the closure tests. Code coverage of the tile closed | All pass, every planted bug caught |
| `AW` 11 | Every regression, seed 1 (the halves are unequal: 5 and 6) | All pass |
| `AW` 13 and 14 | Not built as machines. `make synth` and `make fmax` of the tile | Numbers reported. They decide whether 13 and 14 are allowed and how the compare is built |

Measured and reported: the tile's clock (`make fmax`) at 10 to 14; LUTs, flip-flops and RAM
blocks of the tile, the cluster and `lanesim` at 10, 11 and 12; clocks per simulated cycle of
`mac12x6` on 2 tiles at `AW` 12, and the tiles the compiler needs for it at `AW` 10.

### Decided inside D1, and asked later

Decided inside D1 (a size is a package constant set at build time), open to the owner's veto:
the macro name `LANESIM_AW`, `make AW=<n>`, `build/aw<n>/` for a non-default build, and the
measurement-only macro `LANESIM_AW_TRIAL`.

Asked at step 4, with numbers: the load address is `AW` bits, so the program and the copy
table hold at most 2^`AW` words. A copy table deeper than the rows needs its own size.

### What step 3 measured

Branch `feature/sizes-step3`, 2026-12-09. `AW` 10 is the default build. Its numbers are the ones
of before step 3. LUTs, flip-flops and RAM blocks: Yosys `synth_xilinx` (`make synth AW=<n>`).
Clocks: place and route for a Lattice ECP5-85, an estimate, seeds 1 and 2 (`make fmax AW=<n>`,
`make fmax-lanesim AW=<n>`).

| `AW` | Rows per tile | Tile LUTs | Tile flip-flops | Tile RAMB36 + RAMB18 | Tile clock, MHz | Slowest path of the tile, seed 1 |
|---:|---:|---:|---:|---:|---:|---|
| 10 | 1,024 | 1,378 | 1,715 | 4 + 5 | 164.2 and 165.3 | 6.09 ns, the program memory's read into `IF2` |
| 11 | 2,048 | 1,643 | 1,810 | 4 + 9 | 166.5 and 165.5 | 6.01 ns, a state bank's read into the read stage |
| 12 | 4,096 | 1,812 | 1,873 | 18 + 0 | 140.9 and 147.1 | 7.10 ns, the program memory's read into `IF2` |
| 13, measured only | 8,192 | 2,568 | 2,033 | 36 + 0 | 117.9 and 116.1 | 8.48 ns, the same |
| 14, measured only | 16,384 | 2,933 | 2,129 | 76 + 0 | 90.5 and 95.4 | 11.06 ns, the same |

| `AW` | Cluster, 2 tiles: LUTs | Hostlink: LUTs | `hostlink_regs`: LUTs | `lanesim`, 2 tiles: LUTs | Flip-flops | RAMB36 + RAMB18 | `cluster_clk`, MHz | `host_clk`, MHz |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 10 | 292 | 318 | 106 | 4,608 | 4,438 | 13 + 10 | 158.2 and 158.8 | 90.0 and 92.8 |
| 11 | 300 | 327 | 109 | 5,160 | 4,659 | 14 + 18 | 147.3 and 150.3 | 94.9 and 88.6 |
| 12 | 300 | 333 | 113 | 5,468 | 4,815 | 44 + 0 | 119.6 and 112.0 | 84.1 and 88.4 |

`mac12x6`, 6 copies of `mac12`, 2,803 LUTs and 168 flip-flops:

| | `AW` 12 | `AW` 10 |
|---|---|---|
| Tiles the compiler needs, nothing forced | 2 | 7 (`scale.py`, not run on the machine) |
| Rows used on the fullest tile | 4,086 of 4,096 | 1,022 of 1,024 |
| LUTs run on all tiles together | 3,047 | 4,530 |
| Rows copied per simulated cycle | 14 | 108 |
| Cluster clocks per simulated cycle, the compiler's count | 2,659 | 880 |
| Same, measured on the machine inside one `RUN` of 100 | 2,660.99 | |
| Same, on the machine with a `RUN` of 1 per step | 59,648 | |

A larger tile needs fewer tiles and runs less logic twice. A tile runs one instruction per
clock, so the simulated cycle then takes more clocks, and the clock is slower.

The check of the branch, 2026-12-09, from clean trees. The components were checked at commit
3d27e25 and are unchanged after it. The top level was checked at b044a00.

| Configuration | Ran | Result |
|---|---|---|
| `AW` 10 | The default level on seeds 1 and 2. `make ls-long`. Code coverage of every component and of the top level. Every planted bug on seed 1. `make synth`, the compiler's 91 output files | 15 of 15 steps on each seed, 4 of 4. Coverage closed: the tables of before, except the tile's 2 new lines of the new planted bug (85 of 94 lines hit, 9 excluded). The top level: 3,871 points hit and 211 excluded of 4,082. Caught: 5 in the tile, 5 in the cluster, 14 in the hostlink, the top level's 23 targets, their logs line for line those of step 2's check. Synthesis and the 91 files identical |
| `AW` 12 | Every regression on seeds 1 and 2. Every planted bug on seed 1. `make ls-long`. Code coverage of the tile | Tile 14 and 5 tests, cluster 10 with 2 and with 3 tiles, hostlink 19, top level 66 of 66 (`mac12x6`'s 3 included): all pass, 0 mismatches, every closure test at 100 %. Caught: 5, 5, 14 and the top level's 23 targets. The tile's coverage closed: 85 of 94 lines, 13,646 of 13,794 toggle points |
| `AW` 11 | Every regression on seed 1 | Tile 14 and 5, cluster 10 and 10, hostlink 19, top level 63 of 63: all pass, closure tests at 100 % |

At `AW` 12 three planted bugs of the top level are caught with other counts than at `AW` 10
([testbench README](../../src/uvm/README.md#at-another-aw)). Every other line of the 23 targets
is the same.

## Decisions for the owner

D1 to D6 were answered yes on 2026-12-08. D7 to D10 are details of step 2 that D2 left open.
D11 to D13 are details of step 3, asked on 2026-12-08. D14 follows from the clock measured in
step 3 and decides what step 4 builds, asked on 2026-12-09. All eight are open. Each step is built as recommended on its branch
and is not merged before its questions are answered.

| | Question | Recommendation |
|---|---|---|
| D1 | How is a size chosen: a package constant set by a build macro with a default, or module parameters with the types declared inside the modules? | The package constant. The UVM classes read `tile_pkg::AW` as they do today. Module parameters would make every class that holds a row or an instruction a parameterised class. One build is one configuration either way |
| D2 | Version 2 of the software interface, with fixed field positions and a `SIZES` register? It changes the register offsets and the image format once | Yes. Without it the firmware and the image layout change with every configuration |
| D3 | The ranges: `AW` 10 to 14, `TW` 4 to 10, depths up to 2^18? | Yes. Above `AW` 14 an instruction needs a fourth word |
| D4 | Do the defaults stay 16 tiles, 1,024 rows, 1,024 instructions? | Yes. Every number published so far stays valid |
| D5 | The second configuration that is regressed: `AW` 12, `TW` 6, depths 4,096, in the full check only? | Yes. It is the largest size whose compare still splits into two halves of at most 6 bits |
| D6 | May steps 0 and 1 start before the other answers? They change no behaviour | Yes |
| D7 | Where do the fixed fields of version 2 become the machine's widths: in the registers (`hostlink_regs`), or in a new command format of the hostlink's core? | In the registers. The core, its 93-bit command and its 12 tests stay as verified. The cost is one choice by op in the registers: the address of a `LOAD` and of the other ops sit in different bits |
| D8 | `SIZES` as a parameter of `hostlink_regs` that `lanesim` sets, in the layout [above](#sizes), with the depths as a log2? | Yes. The hostlink stays free of the other components' packages. A log2 keeps it one word; `lanesim` then takes only depths that are powers of two |
| D9 | Which images does a machine accept: only one whose sizes word equals `SIZES`, or any with the same tile count and `AW` whose two depths are at most the machine's? | The second. The tile count and `AW` change what the image's words mean; a depth is only a limit. The designs of the checks are compiled with a program depth of 16 or 20 to force a split, and they run on the default machine (1,024). Cost: 3 compares in the firmware instead of 1. The recommendation was "equal exactly" until the first build on 2026-12-08 showed that those images would be refused |
| D10 | A new planted bug in the registers, caught by the register tests: the address of every command is taken in the `LOAD` form? | Yes. The choice by op is the new logic of D7; the bug shows that a test checks it. It stays the hostlink's bug: the machine's tests plant only the top level's wiring bugs |
| D11 | What does step 3 check at which `AW`: [the table above](#what-the-check-of-step-3-runs) (everything at 12, the regressions at 11), or everything at both? | The table above. 11 differs from 12 only in the compare's unequal halves, which the tile's regression exercises. Everything at both adds about 2 hours to every full check |
| D12 | Code coverage at `AW` 12: closed in the tile only, in every component, or nowhere? | In the tile only. The compare and the memory addresses are the tile's. The other components carry the wider words through; their covergroups and planted bugs show that. Every component adds about 15 minutes, the top level 40 |
| D13 | A new planted bug in the tile: the top bit of a row's address is dropped on the way to the state memory? | Yes. It is the bug this step can introduce. It must be caught at 10 and at 12 |
| D14 | `AW` 13 and 14 (8,192 and 16,384 rows): D3 allows them, step 3 builds 10 to 12. The tile's clock estimate is 116 to 118 MHz at 13 and 90 to 95 MHz at 14, against 164 at 10 ([measured](#what-step-3-measured)). Allow them as the tile is, allow them only with one more register after the program memory, or stop at 12? | Allow them as the tile is, built and checked in step 4. The slower clock is paid only by a build that chooses those sizes. The register would be a new stage in the tile's fetch at every size, the default included, so the default tile would no longer be the verified one. That is its own proposal, if the clock at those sizes matters later |

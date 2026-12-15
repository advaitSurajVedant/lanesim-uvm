# cluster

**The control and the exchange that let several [tiles](../tile/README.md) run one design together.**

**State: RTL and a UVM testbench of the cluster alone, with a tile responder in place of the
tiles. The tiles are outside the cluster and are wired to it at the [top level](../../rtl/README.md)
(`system_cluster`), where the cluster is also tested with real tiles. Synthesized; placed and
routed alone and with 2 tiles (estimate).** The test plan and results are in
[uvm/README.md](uvm/README.md).

## Why

One tile holds 1,024 rows and 1,024 instructions. A design larger than that is split over
several tiles. A flip-flop computed on one tile and read on another then has to travel between
them.

## Interface

![The cluster: control and exchange, the host side and the tile side](docs/img/blocks.svg)

All ports are on one clock. Bits are given at the default `AW` = 10, the tile's row address
width; [Sizes](#sizes) gives them at `AW` 11 and 12. The cluster has two sides: the host side, which a host or the
[hostlink](../hostlink/README.md) drives, and the tile side, which goes to `TILES` tiles.

**Host side**

| Signal | Direction | Bits | Meaning |
|---|---|---:|---|
| `clk` | in | 1 | Clock. Everything happens on the rising edge |
| `rst_n` | in | 1 | Reset, active low, asynchronous |
| `load_we` | in | 1 | Write one word of the compiled design. See [Loading](#loading) |
| `load_sel`, `load_tile`, `load_addr` | in | 2, 4, 10 | Which kind of word, for which tile, at which address |
| `load_wdata` | in | 75 | The word |
| `row_we`, `row_re` | in | 1, 1 | Write or read one row of tile `row_tile` |
| `row_tile`, `row_addr`, `row_wdata` | in | 4, 11, 64 | The tile, the [row field](../tile/README.md#rows-and-lanes) and the value to write |
| `row_rdata`, `row_rvalid` | out | 64, 1 | The row asked for `HOST_RD_LAT` = 5 clocks earlier |
| `start` | in | 1 | One-clock pulse: run one simulated cycle |
| `busy` | out | 1 | A run or its exchange is in progress |
| `done` | out | 1 | One-clock pulse when the exchange has ended |
| `error` | out | 1 | A rule was broken. Stays high until reset. See [Errors](#errors) |
| `cycles` | out | 32 | Runs finished since reset |

The host may load, write and read only while `busy` is low. Once after reset it loads the
design and writes the starting value of every row the design expects. Then, for every clock
cycle of the design, it writes the input rows, pulses `start`, waits for `done` and reads the
output rows.

**Tile side.** Each port drives or reads the [tile port](../tile/README.md#interface) of the
same name without the `tile_` prefix. A port "to each tile" is an array of `TILES`; a shared
port goes to every tile.

| Signal | Direction | Bits | To | Meaning |
|---|---|---:|---|---|
| `tile_start` | out | 1 | shared | Starts every tile on the same clock |
| `tile_prog_we` | out | 1 | each tile | Write `tile_prog_wdata` into this tile's program memory |
| `tile_prog_addr`, `tile_prog_wdata` | out | 10, 75 | shared | The address (all 10 bits of `load_addr`) and the instruction |
| `tile_cfg_ff_base` | out | 10 | each tile | The tile's first flip-flop row, from `LOAD_FF_BASE` |
| `tile_row_we`, `tile_row_re` | out | 1, 1 | each tile | Write or read one row of this tile |
| `tile_row_addr` | out | 11 | each tile | The row field |
| `tile_row_wdata` | out | 64 | shared | The row to write |
| `tile_row_rdata` | in | 64 | each tile | The row, taken `ROW_RD_LAT` = 4 clocks after `tile_row_re` |
| `tile_done` | in | 1 | each tile | The tile's run has ended |
| `tile_error` | in | 1 | each tile | The tile's `error` |

The cluster does not use a tile's `busy`, `row_rvalid` or `cycles`. It relies on the tile's
[timing](../tile/README.md#timing): the row read latency, and one `done` per `start`. It keeps
every rule the tile puts on its inputs: one row access per clock, no row access and no program
write while the tile runs, the first flip-flop row steady over a run, and `start` only to an idle
tile.

| Parameter | Default | Meaning |
|---|---:|---|
| `TILES` | 2 | Number of tiles, 1 to 16 (2^`TW`). Checked at build time: another value stops the build |
| `XCHG_DEPTH` | 2^`AW`: 1,024 | Entries in the exchange table, 2 to 2^`LAW` (1,024 at `AW` 10, what the load address reaches). Checked at build time |
| `LANES` | 64 | Bits per row, on both sides |
| `BUGS` | `5'b00000` | One bit per planted bug. Only testbenches change it. See [uvm/README.md](uvm/README.md) |

A tile number is 4 bits on every port, whatever `TILES` is. The tiles' `PROG_DEPTH` is set where
they are instantiated; the cluster sends the full `AW`-bit program address (10 bits at `AW` 10).

## Loading

Everything the [compiler](../compiler/README.md) produces goes in through the load port, one
word per clock.

| `load_sel` | Name | The word | Uses |
|---:|---|---|---|
| 0 | `LOAD_PROG` | One instruction, 75 bits | `load_tile`, `load_addr` |
| 1 | `LOAD_FF_BASE` | The tile's first flip-flop row, 10 bits | `load_tile` |
| 2 | `LOAD_XCHG` | One exchange entry, in the copy entry's load word below | `load_addr` |
| 3 | `LOAD_XCHG_LEN` | The number of exchange entries, 11 bits | |

The first flip-flop row and the length sit in the low bits of `load_wdata`. A copy entry has
fixed field positions, sized for the largest machine. The cluster uses the low `RW` bits of
each row field and the low `TW` bits of each tile, and ignores every other bit:

| `load_wdata` bits | Field |
|---|---|
| 15:0 | `src_row`, the source row field |
| 25:16 | `src_tile`, the source tile |
| 47:32 | `dst_row`, the destination row field |
| 57:48 | `dst_tile`, the destination tile |

The source is the low 32-bit word, the destination the next one. The table keeps the
[30 bits of an entry](#the-exchange). The build stops if `RW` is above 16, `TW` above 10 or
the load word is below 64 bits.

After reset the exchange
table is empty and every tile's first flip-flop row is 0. A load while `busy` is high is
ignored. Reset clears the table length and the first flip-flop rows, not the memories. A load
takes effect on the next clock: a `LOAD_FF_BASE` changes the translation of a row access or a
`start` in the clock right after it (`sys_neighbour_test` in the [top-level tests](../../uvm/README.md)).

## The exchange

Only flip-flop values cross between tiles, and only between runs. A tile that reads a flip-flop
of another tile reads it from a **mailbox row**: a plain row of its own that the exchange
fills. Logic that two tiles both need is computed on both.

One exchange entry copies one row. At `AW` = 10:

```
 29     26 25          15 14     11 10           0
+---------+--------------+---------+--------------+
| src_tile|   src_row    | dst_tile|   dst_row    |
+---------+--------------+---------+--------------+
     4           11           4           11
```

`src_row` and `dst_row` are row fields. For a flip-flop, `src_row` names its current value.

A run has three steps:

| Step | What happens |
|---|---|
| 1. Run | `tile_start` starts every tile on the same clock |
| 2. Wait | Until every tile has pulsed `tile_done`. The flip-flops now hold their new values |
| 3. Exchange | Entries 0 to length - 1, in order: read `src_row` of `src_tile`, write it to `dst_row` of `dst_tile` `XCHG_LAG` = 5 clocks later. Then `done` pulses |

A table must keep two rules. The cluster does not check them; the compiler does.

| Rule | Why |
|---|---|
| No entry reads a row that another entry writes | Reads run ahead of writes, so the copy would see the old or the new value |
| No two entries write the same row | The later one would win |

## Errors

| What happens | The cluster |
|---|---|
| A tile sets its `error` (`tile_error`) | Sets `error` |
| A load or a row write names a tile at or above `TILES` | Ignores it and sets `error` |
| A row read names a tile at or above `TILES` | Answers it with 0 after 5 clocks, like any read, and sets `error` |
| An exchange entry names a tile at or above `TILES` | Skips the entry and sets `error`. The entry still takes its clock |
| `LOAD_XCHG_LEN` above `XCHG_DEPTH` | Ignores it and sets `error` |

`error` is a register. It rises in the clock after its cause. For a tile, that is the clock
after its `tile_error` is first high, at any clock of the run. It stays high until reset.

## Timing

| | Clocks |
|---|---:|
| A run: `busy` is high for | L + 9 + X + S + C |
| `row_re` to `row_rvalid` (`HOST_RD_LAT` = `ROW_RD_LAT` + 1) | 5 |

L is the longest program of any tile, in instructions. X is the number of exchange entries. S
is the number of stalls: the exchange waits one clock when its next read is for the tile that
an earlier entry's write reaches in that clock, because a tile's row port takes one access per
clock. A write reaches its tile `XCHG_LAG` = `ROW_RD_LAT` + 1 = 5 clocks after its read. **C = 7**:
1 clock in which the last tile's `done` is seen, and 6 for an end marker that follows the last
entry through the copy pipeline (`RUN_C` = 2 + `XCHG_LAG` in [`rtl/cluster_pkg.sv`](rtl/cluster_pkg.sv)).
`ROW_RD_LAT` is the tile's row read latency ([tile timing](../tile/README.md#timing)). L + 9 is
the time from `tile_start` to the last `tile_done`, less 1.

## Architecture

The figure is the one under [Interface](#interface).

| Module | Job |
|---|---|
| [`cluster_pkg`](rtl/cluster_pkg.sv) | The load kinds, the exchange entry and its load word, the tile number width, `XCHG_LAG`, `HOST_RD_LAT`, C |
| [`cluster_ctrl`](rtl/cluster_ctrl.sv) | `busy`, `done`, `error`, `cycles`. Starts the tiles, waits for all of them, starts the exchange. Decodes the load port; holds each tile's first flip-flop row |
| [`cluster_exchange`](rtl/cluster_exchange.sv) | The exchange table and the copy pipeline. The row port mux of every tile |
| [`cluster`](rtl/cluster.sv) | The two modules above and the ports of both sides. Only wiring |

The cluster's RTL is its own files and the tile's package (`tile_pkg`: the row field, the
instruction, `ROW_RD_LAT`). The exchange table is a `tile_sdp_ram` from the tile's folder.

The row port of each tile is driven by the host while `busy` is low and by the exchange during
step 3. A host read passes one register more than in the tile, so it is answered after 5
clocks.

**The copy pipeline.** The exchange table is one block RAM. Its output goes only into a holding
register, through one mux (load or hold), and the table reads the entry after it. The entry in
the holding register has the read slot: it raises `tile_row_re` of `src_tile`. The tile answers
`ROW_RD_LAT` = 4 clocks later; the row is registered, and in the next clock written to `dst_row`
of `dst_tile`. So reads run 5 clocks ahead of writes, and one row moves per clock. A read slot
waits while the write in that clock is for its tile. The stall, the read, the skip, the tile
select and the next table address come from registers only: the holding register, a count of
entries left and the write slot. After the last entry an end marker takes one read slot and
passes the same 5 stages; when it leaves, every write is done and `done` pulses.

## Sizes

The tile's row address width `AW` is a choice of the build: the macro `LANESIM_AW` sets
`tile_pkg::AW`, and every width of the cluster follows from the packages (`cluster_pkg`: `LAW`
= `AW`, `LW` = `IW`, `XLW` = `LAW` + 1, the entry of 2 x (`TW` + `RW`) bits). The cluster reads no
macro itself. `make AW=<n> <target>` passes the macro to Verilator and to Yosys and builds
under `build/aw<n>/`. Without `AW`, or with `AW=10`, every path and command is the one above.
The tile's build-time check allows 10 to 12.

| Width | Name | `AW` 10 | `AW` 11 | `AW` 12 |
|---|---|---:|---:|---:|
| `load_addr`, `tile_prog_addr`, `tile_cfg_ff_base`, a `LOAD_FF_BASE` word | `AW` | 10 | 11 | 12 |
| `load_wdata`, `tile_prog_wdata`, a `LOAD_PROG` word | `IW` | 75 | 80 | 85 |
| `row_addr`, `tile_row_addr`, `src_row`, `dst_row` | `RW` = `AW` + 1 | 11 | 12 | 13 |
| An exchange entry | `XW` = 2 x (`TW` + `RW`) | 30 | 32 | 34 |
| A `LOAD_XCHG_LEN` word | `XLW` = `AW` + 1 | 11 | 12 | 13 |
| Default `XCHG_DEPTH`, entries | 2^`AW` | 1,024 | 2,048 | 4,096 |

The copy entry's load word keeps its positions at every `AW`: a row field fits the 16 bits of
its position up to `AW` 15.

The cluster alone, `TILES` = 2, `make synth AW=<n>`, 2026-12-09. The exchange table is
2^`AW` entries deep (the default `XCHG_DEPTH`).

| `AW` | LUTs | Flip-flops | Block RAM | SRL |
|---:|---:|---:|---|---:|
| 10 | 292 | 269 | 1 RAMB36 | 23 |
| 11 | 300 | 276 | 2 RAMB36 | 24 |
| 12 | 300 | 282 | 4 RAMB36 | 25 |

## Numbers

The cluster alone, without tiles, `TILES` = 2. Measured on 2026-12-05 in this folder, the `make fmax` rows on 2026-12-06.

| | Value | From |
|---|---|---|
| LUTs, flip-flops, block RAM | 292 (+ 23 SRL), 269, 1 RAMB36 | `make synth` (Yosys `synth_xilinx`, AMD 7 series) |
| Longest path between registers | 10 gates | `make depth` (unit delay per gate, not timing) |
| Clock speed, placed and routed (estimate) | 169.9 MHz on both seeds | `make fmax`, 2 seeds (nextpnr, Lattice ECP5-85), 2026-12-06 |
| Slowest path, seed 1 | 5.89 ns: the exchange table's block RAM output to the holding register (`xr_entry`) | `make fmax`, 2026-12-06 |
| Cells | 392 LUT4, 447 flip-flops, 2 block RAMs (DP16KD) | `make fmax` (Yosys `synth_ecp5`), 2026-12-06 |
| With tiles: clocks per simulated cycle, clock speed, longest path | See `system_cluster` in [rtl/README.md](../../rtl/README.md#numbers) | `make perf`, `make fmax`, `make depth` in the main directory |

The clock speed has no I/O pads, so paths that start or end at a port are not timed. Alone, every
path to and from the tile side ends at a port. With tiles the slowest path is inside a tile.

## Run it

```bash
make lint                 # Verilator lint with 1, 2, 3 and 16 tiles
make regress              # UVM: the row-level tests on the cluster with a tile responder
make mutants              # planted RTL bugs; every one must be caught
make synth                # LUTs, flip-flops, block RAM
make depth                # gates on the longest path into every register
make fmax                 # clock speed on a Lattice ECP5-85 (place and route)
make help                 # every target
make AW=12 regress        # the same targets for a tile of 4,096 rows, in build/aw12/
```

`make depth` stays at `AW` 10: `tools/depth.py` takes no macros.

Tests with real tiles, and the split designs, run in the main directory ([uvm/README.md](../../uvm/README.md)).

## Limits

- **Flip-flops only.** A signal that is not a flip-flop cannot cross. The compiler computes it
  on every tile that needs it.
- **One row per clock.** The exchange copies one row per clock for the whole cluster.
- **A row read takes 5 clocks.** A host that waits for each answer pays 5 clocks per read.
- **The table rules are not checked in hardware.**
- **Clock speed is an estimate.** Placed and routed by an open tool (nextpnr) with no I/O pads. Not run on a board.

## Decisions

| Decision | Choice | Why |
|---|---|---|
| How a row crosses | Mailbox rows filled by the exchange | The tile does not change. Each tile's program depends only on its own logic |
| When | Once per simulated cycle, after every tile has ended its run | One fixed point where all tiles agree |
| Topology | One exchange for all tiles, one row per clock | The smallest hardware |
| How many tiles | `TILES`, 1 to 16 | 4 bits name a tile |
| How a design is split | By flip-flop, tiles filled in order. See the [compiler](../compiler/README.md) | The simplest split that keeps the mailbox rule |
| Start and end | One `start` and one `done` for the whole cluster | The host sees one machine |
| Registers between the exchange table and the tiles | A holding register on the table output; the tile's row port in two stages. `XCHG_LAG` = 5, C = 7 | Cost: 2 clocks per run and 2 of host I/O, 88 → 92 clocks per simulated cycle on `acc2`, 96 → 100 on `acc3`. Benefit: 83 → 148 to 157 MHz with 2 tiles (`make fmax` with the tiles inside the cluster, 2026-12-05; 152 to 156 MHz for `system_cluster` with 2 tiles, 2026-12-06) |
| A row read of a tile at or above `TILES` | Answered with 0, and `error` is set | A host that waits for every `row_rvalid` never hangs |
| Where the tiles are | Outside the cluster. The cluster has a tile side; `system_cluster` at the [top level](../../rtl/README.md) wires `TILES` tiles to it | Each component compiles and is tested alone. Every connection between components lives at the top level |

## Stages

- [x] 0. Decisions and specification
- [x] 1. RTL and a smoke test with 2 tiles
- [x] 2. The compiler splits a design over tiles
- [x] 3. UVM: random programs and exchange tables against a model
- [x] 4. UVM: a split design against its own RTL
- [x] 5. Coverage closure, planted bugs caught
- [x] 6. Measurements written into this page
- [x] 7. Tiles outside the cluster: the cluster tested alone with a tile responder, the tests with real tiles at the top level

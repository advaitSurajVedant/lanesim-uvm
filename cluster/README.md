# cluster

**Several [tiles](../tile/README.md) that run one design together, and the exchange that copies rows between them.**

**State: RTL and UVM testbench. 9 of 9 row-level tests pass with 2 and with 3 tiles, coverage
100%. The accumulator split over 2 and over 3 tiles passes 5 of 5 design-level tests. Synthesized
without the tiles. Placed and routed with 2 tiles by an open tool, as an estimate; not run on a board.** The test plan and results are in
[uvm/README.md](uvm/README.md).

## Why

One tile holds 1,024 rows and 1,024 instructions. A design larger than that is split over
several tiles. A flip-flop computed on one tile and read on another then has to travel between
them.

## Interface

![The cluster: tiles, the exchange and the ports](docs/img/blocks.svg)

All ports are on one clock.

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

| Parameter | Default | Meaning |
|---|---:|---|
| `TILES` | 2 | Number of tiles, 1 to 16 |
| `XCHG_DEPTH` | 1,024 | Entries in the exchange table |
| `LANES` | 64 | Passed to every tile |
| `PROG_DEPTH` | 1,024 | Passed to every tile |
| `BUGS` | `4'b0000` | One bit per planted bug. Only testbenches change it. See [uvm/README.md](uvm/README.md) |

A tile number is 4 bits on every port, whatever `TILES` is.

## Loading

Everything the [compiler](../compiler/README.md) produces goes in through the load port, one
word per clock.

| `load_sel` | Name | The word | Uses |
|---:|---|---|---|
| 0 | `LOAD_PROG` | One instruction, 75 bits | `load_tile`, `load_addr` |
| 1 | `LOAD_FF_BASE` | The tile's first flip-flop row, 10 bits | `load_tile` |
| 2 | `LOAD_XCHG` | One exchange entry, 30 bits | `load_addr` |
| 3 | `LOAD_XCHG_LEN` | The number of exchange entries, 11 bits | |

A word shorter than 75 bits sits in the low bits of `load_wdata`. After reset the exchange
table is empty and every tile's first flip-flop row is 0. A load while `busy` is high is
ignored. Reset clears the table length and the first flip-flop rows, not the memories. A load
takes effect on the next clock: a `LOAD_FF_BASE` changes the translation of a row access or a
`start` in the clock right after it (`sys_neighbour_test` in the [top-level tests](../uvm/README.md)).

## The exchange

Only flip-flop values cross between tiles, and only between runs. A tile that reads a flip-flop
of another tile reads it from a **mailbox row**: a plain row of its own that the exchange
fills. Logic that two tiles both need is computed on both.

One exchange entry copies one row:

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
| 1. Run | Every tile starts its program on the same clock |
| 2. Wait | Until every tile has ended its run. The flip-flops now hold their new values |
| 3. Exchange | Entries 0 to length - 1, in order: read `src_row` of `src_tile`, write it to `dst_row` of `dst_tile` `XCHG_LAG` = 5 clocks later. Then `done` pulses |

A table must keep two rules. The cluster does not check them; the compiler does.

| Rule | Why |
|---|---|
| No entry reads a row that another entry writes | Reads run ahead of writes, so the copy would see the old or the new value |
| No two entries write the same row | The later one would win |

## Errors

| What happens | The cluster |
|---|---|
| A tile sets its `error` | Sets `error` |
| A load or a row write names a tile at or above `TILES` | Ignores it and sets `error` |
| A row read names a tile at or above `TILES` | Answers it with 0 after 5 clocks, like any read, and sets `error` |
| An exchange entry names a tile at or above `TILES` | Skips the entry and sets `error`. The entry still takes its clock |
| `LOAD_XCHG_LEN` above `XCHG_DEPTH` | Ignores it and sets `error` |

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
`ROW_RD_LAT` is the tile's row read latency ([tile timing](../tile/README.md#timing)).

## Architecture

The figure is the one under [Interface](#interface).

| Module | Job |
|---|---|
| [`cluster_pkg`](rtl/cluster_pkg.sv) | The load kinds, the exchange entry, the tile number width, `XCHG_LAG`, `HOST_RD_LAT`, C |
| [`cluster_ctrl`](rtl/cluster_ctrl.sv) | `busy`, `done`, `error`, `cycles`. Starts the tiles, waits for all of them, starts the exchange. Decodes the load port; holds each tile's first flip-flop row |
| [`cluster_exchange`](rtl/cluster_exchange.sv) | The exchange table and the copy pipeline. The row port mux of every tile |
| [`cluster`](rtl/cluster.sv) | The tiles and the two modules above. Only wiring |

The row port of each tile is driven by the host while `busy` is low and by the exchange during
step 3. A host read passes one register more than in the tile, so it is answered after 5
clocks.

**The copy pipeline.** The exchange table is one block RAM. Its output goes only into a holding
register, through one mux (load or hold), and the table reads the entry after it. The entry in
the holding register has the read slot: it raises `row_re` of `src_tile`. The tile answers
`ROW_RD_LAT` = 4 clocks later; the row is registered, and in the next clock written to `dst_row`
of `dst_tile`. So reads run 5 clocks ahead of writes, and one row moves per clock. A read slot
waits while the write in that clock is for its tile. The stall, the read, the skip, the tile
select and the next table address come from registers only: the holding register, a count of
entries left and the write slot. After the last entry an end marker takes one read slot and
passes the same 5 stages; when it leaves, every write is done and `done` pulses.

## Numbers

All on 2026-12-05. The design is the tile's accumulator test design, `acc_checked` (38
instructions on one tile). Before → after is without and with the registers on the row port.

| | Value | From |
|---|---|---|
| Clocks per simulated cycle, one tile | 72 → 48 running + 26 host I/O = 74 | `make perf` in `../tile` (counted by the UVM driver) |
| Clocks per simulated cycle, split over 2 tiles (`acc2`) | 88 → 53 running + 39 host I/O = 92 | `make perf SPLIT=2` |
| Clocks per simulated cycle, split over 3 tiles (`acc3`) | 96 → 61 running + 39 host I/O = 100 | `make perf SPLIT=3` |
| LUTs, cluster without its tiles, 2 tiles | 286 (+ 15 SRL) → 290 (+ 23 SRL) | `make synth` (Yosys `synth_xilinx`, AMD 7 series; each tile a black box with its ports) |
| Flip-flops, same | 234 → 269 | `make synth` |
| Block RAM, same | 1 RAMB36 (the exchange table) | `make synth` |
| Longest path between registers, 2 tiles included | 20 → 10 gates | `make depth` (unit delay per gate, not timing) |
| Clock speed, placed and routed, 2 tiles (estimate) | 83 MHz (82.8 to 83.5) → 157 to 160 MHz (157.3 to 160.2) | `make fmax`, 2 seeds |
| Slowest path | seed 1: a tile's program block RAM output to the instruction register in `tile_decode`, 6.36 ns. Seed 2: the exchange table's block RAM output, one LUT, the entry register, 6.24 ns | `make fmax` |

The clock speed comes from nextpnr for a Lattice ECP5-85 (speed grade 8) with no I/O pads, so paths to and from the ports are not counted. It is the tool's estimate, not a measurement on a board.

Both slowest paths start at a block RAM output. Both seeds are below the tile alone (164 to
165 MHz) because the paths are routed farther in the cluster.

A design this small is slower split than on one tile: the exchange adds its clocks and the host
writes every input to each tile that reads it. A split pays off only for a design that does
not fit one tile.

The 10-gate paths end in a tile's stage P (the exchange's read slot through the row port mux)
and in the exchange's count of entries left.

## Run it

```bash
make lint                 # Verilator lint with 1, 2, 3 and 16 tiles
make regress              # UVM: row-level tests (TILES=3), then acc split over 2 and 3 tiles
make mutants              # planted RTL bugs and a changed exchange entry; every one must be caught
make split SPLIT=2        # only the compiler's split, into build/acc2/
make perf SPLIT=3         # clocks per simulated cycle
make synth                # LUTs, flip-flops, block RAM without the tiles
make depth                # gates on the longest path into every register
make fmax                 # clock speed with 2 tiles on a Lattice ECP5-85 (place and route)
make help                 # every target
```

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
| Registers between the exchange table and the tiles | A holding register on the table output; the tile's row port in two stages. `XCHG_LAG` = 5, C = 7 | Cost: 2 clocks per run and 2 of host I/O, 88 → 92 clocks per simulated cycle on `acc2`, 96 → 100 on `acc3`. Benefit: 83 → 148 to 157 MHz with 2 tiles (`make fmax`, 2026-12-05) |
| A row read of a tile at or above `TILES` | Answered with 0, and `error` is set | A host that waits for every `row_rvalid` never hangs |

## Stages

- [x] 0. Decisions and specification
- [x] 1. RTL and a smoke test with 2 tiles
- [x] 2. The compiler splits a design over tiles
- [x] 3. UVM: random programs and exchange tables against a model
- [x] 4. UVM: a split design against its own RTL
- [x] 5. Coverage closure, planted bugs caught
- [x] 6. Measurements written into this page

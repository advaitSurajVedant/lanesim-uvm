# cluster

**Several [tiles](../tile/README.md) that run one design together, and the exchange that copies rows between them.**

**State: specification. No RTL yet.** What will be tested, and how, is in [uvm/README.md](uvm/README.md).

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
| `row_rdata`, `row_rvalid` | out | 64, 1 | The row asked for 3 clocks earlier |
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
table is empty and every tile's first flip-flop row is 0.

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
| 3. Exchange | Entries 0 to length - 1, in order: read `src_row` of `src_tile`, write it to `dst_row` of `dst_tile`. Then `done` pulses |

A table must keep two rules. The cluster does not check them; the compiler does.

| Rule | Why |
|---|---|
| No entry reads a row that another entry writes | Reads run ahead of writes, so the copy would see the old or the new value |
| No two entries write the same row | The later one would win |

## Errors

| What happens | The cluster |
|---|---|
| A tile sets its `error` | Sets `error` |
| A load or a row access names a tile at or above `TILES` | Ignores it and sets `error` |
| An exchange entry names a tile at or above `TILES` | Skips the entry and sets `error` |

## Timing

| | Clocks |
|---|---:|
| A run: `busy` is high for | L + 9 + X + S + C |
| `row_re` to `row_rvalid` | 3 |

L is the longest program of any tile, in instructions. X is the number of exchange entries. S
is the number of stalls: the exchange waits one clock when its next read and a pending write
are for the same tile, because a tile's row port takes one access per clock. C is the fixed
length of the exchange pipeline. It is set when the RTL is written.

## Architecture

The figure is the one under [Interface](#interface).

| Module | Job |
|---|---|
| `cluster_pkg` | The load kinds, the exchange entry and the tile number width |
| `cluster_exchange` | The exchange table and the copy pipeline |
| `cluster_ctrl` | `busy`, `done`, `error`, `cycles`. Starts the tiles, waits for all of them, starts the exchange |
| `cluster` | The tiles, each tile's first-flip-flop-row register and the row port mux. Only wiring |

The row port of each tile is driven by the host while `busy` is low and by the exchange during
step 3.

## Limits

- **Flip-flops only.** A signal that is not a flip-flop cannot cross. The compiler computes it
  on every tile that needs it.
- **One row per clock.** The exchange copies one row per clock for the whole cluster.
- **The table rules are not checked in hardware.**

## Decisions

| Decision | Choice | Why |
|---|---|---|
| How a row crosses | Mailbox rows filled by the exchange | The tile does not change. Each tile's program depends only on its own logic |
| When | Once per simulated cycle, after every tile has ended its run | One fixed point where all tiles agree |
| Topology | One exchange for all tiles, one row per clock | The smallest hardware |
| How many tiles | `TILES`, 1 to 16 | 4 bits name a tile |
| How a design is split | By flip-flop, tiles filled in order. See the [compiler](../compiler/README.md) | The simplest split that keeps the mailbox rule |
| Start and end | One `start` and one `done` for the whole cluster | The host sees one machine |

## Stages

- [x] 0. Decisions and specification
- [ ] 1. RTL and a smoke test with 2 tiles
- [ ] 2. The compiler splits a design over tiles
- [ ] 3. UVM: random programs and exchange tables against a model
- [ ] 4. UVM: a split design against its own RTL
- [ ] 5. Coverage closure, planted bugs caught
- [ ] 6. Measurements written into this page

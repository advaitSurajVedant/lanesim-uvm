# system

**The components wired together: `system_cluster` (the cluster and its tiles) and `system` (the hostlink and `system_cluster`). A host on its own clock runs a compiled design on the tiles.**

This is the top-level RTL, not a component. Each component is tested on its own in its folder; the components
are tested together in the top-level `src/uvm/`.

| Module | What it wires | Ports |
|---|---|---|
| `system_cluster` | The [cluster](../components/cluster/README.md) and `TILES` [tiles](../components/tile/README.md) | The cluster's host side |
| `system` | The [hostlink](../components/hostlink/README.md) and `system_cluster` | The host's command and result ports, two clocks |

**State: RTL and a UVM testbench at two levels: `system_cluster` driven directly on the
cluster's ports, and `system` with a controller that runs the accumulator design through the
hostlink, both compared with the design's own RTL. Placed and routed by an open tool as an
estimate; not run on a board.** What is tested, and how, is in
[uvm/README.md](../uvm/README.md).

## Why

The [hostlink](../components/hostlink/README.md) was verified against a model of the cluster, and the
[cluster](../components/cluster/README.md) with a host on its own ports. Neither showed that the two work
together on a real design, or what the host I/O costs then. And the cluster is tested alone,
with a responder in place of its tiles, so the cluster wired to real tiles needs its own tests.
Driven directly, `system_cluster` spends 39 clocks per simulated cycle on host I/O for the
accumulator split over 2 tiles. Through the hostlink it spends 22 ([Numbers](#numbers)).

## system: interface

![The system: a host, the hostlink, the cluster](../../docs/img/system_blocks.svg)

| Signal | Direction | Bits | Meaning |
|---|---|---:|---|
| `host_clk` | in | 1 | The host's clock |
| `cluster_clk` | in | 1 | The cluster's clock |
| `rst_n` | in | 1 | Reset of both, active low, asynchronous. See [Reset](#reset) |
| `cmd_valid`, `cmd_ready` | in, out | 1, 1 | A command is taken on a `host_clk` edge where both are high |
| `cmd` | in | 93 | The command: `WRITE`, `RUN`, `READ`, `LOAD`, as the [hostlink](../components/hostlink/README.md#commands) defines them |
| `rsp_valid`, `rsp_ready` | out, in | 1, 1 | A result is taken on a `host_clk` edge where both are high |
| `rsp` | out | 64 | The result: a row for a `READ`, `{31'b0, error, cycles}` for a `RUN` |

Everything else is the hostlink's and the cluster's. The top level owns only the wiring.

| Parameter | Default | Meaning |
|---|---:|---|
| `TILES` | 2 | Tiles in the cluster, 1 to 16 |
| `PROG_DEPTH` | 1,024 | Instructions per tile |
| `XCHG_DEPTH` | 1,024 | Entries in the exchange table |
| `DEPTH` | 16 | Words in each hostlink FIFO |
| `BUGS` | 0 | One bit per planted wiring bug (`system_pkg`). Only testbenches change it |

The hostlink's `ROW_LAT` is set from the cluster's `cluster_pkg::HOST_RD_LAT` (5), so the two
cannot disagree. The cluster's `LANES` is set from `hostlink_pkg::ROW_W` (64), for the same reason.

## system: inside

| Module | Clock | Job |
|---|---|---|
| `system_pkg` | | The planted bugs of `system` and `system_cluster` |
| `hostlink` | Both | Commands in, results out. Drives the cluster's load port, row port and `start` |
| `hostlink_reset` | Cluster | A second copy: releases `rst_n` in step with `cluster_clk` for the cluster |
| `system_cluster` | Cluster | The cluster and `TILES` tiles, below |
| `system` | Both | Wires only. The signals between the hostlink and the cluster carry the cluster's port names |

## system_cluster

![system_cluster: the cluster and its tiles](../../docs/img/system_cluster.svg)

Its ports are the cluster's [host side](../components/cluster/README.md#interface), one clock. Everything
inside is wiring: each port of the cluster's [tile side](../components/cluster/README.md#interface) goes to
the [tile port](../components/tile/README.md#interface) of the same name without `tile_`.

| Parameter | Default | Meaning |
|---|---:|---|
| `TILES` | 2 | Tiles, 1 to 16 |
| `XCHG_DEPTH` | 1,024 | Entries in the exchange table |
| `LANES` | 64 | Bits per row |
| `PROG_DEPTH` | 1,024 | Instructions per tile |
| `BUGS` | 0 | One bit per planted wiring bug (`system_pkg`). `system` passes its own down |

| Module | Job |
|---|---|
| `cluster` | Control and exchange: starts the tiles, waits for all, copies rows, the host side |
| `tile` | `TILES` copies, `g_tile[k].u_tile` |
| `system_cluster` | Wires only |

**The wiring between the cluster and the tiles**

| Cluster port | Tile port | To |
|---|---|---|
| `tile_start` | `start` | every tile |
| `tile_prog_we[k]` | `prog_we` | tile k |
| `tile_prog_addr` | `prog_addr` | every tile, the low log2(`PROG_DEPTH`) bits |
| `tile_prog_wdata` | `prog_wdata` | every tile |
| `tile_cfg_ff_base[k]` | `cfg_ff_base` | tile k |
| `tile_row_we[k]`, `tile_row_re[k]`, `tile_row_addr[k]` | `row_we`, `row_re`, `row_addr` | tile k |
| `tile_row_wdata` | `row_wdata` | every tile |
| `tile_row_rdata[k]` | `row_rdata` | from tile k |
| `tile_done[k]`, `tile_error[k]` | `done`, `error` | from tile k |
| | `busy`, `row_rvalid`, `cycles` | not connected; `system_cluster_sva` reads `busy` and `row_rvalid` |

## Reset

One input, `rst_n`, resets the hostlink and the cluster. The hostlink releases it on each side
through its own `hostlink_reset`. The cluster gets a third copy, released in step with
`cluster_clk`, so the cluster never leaves reset between two clock edges (assertion
`a_reset_on_edge`).

On hardware the two copies on `cluster_clk`, the hostlink's own and the cluster's, can release
one clock apart. This is harmless. The hostlink issues nothing for `ROW_LAT` + 1 = 6 clocks after
its reset (the `boot` counter in `hostlink_exec`), and its outputs `load_we`, `row_we`, `row_re`
and `start` are low in reset. The simulation releases both on the same edge, so this is
reasoning, not a test result.

After a reset in traffic every queued command and result is gone, a `RUN` stops, and the
cluster's `error`, `cycles`, table length and first flip-flop rows are 0. The cluster's
memories keep their contents. A host must load the design again (the table length and the
first flip-flop rows are lost), and the design's flip-flop rows hold whatever the last run left.
The testbench then runs 2 simulated cycles with the design's own reset input high in every lane.

## Planted wiring bugs

`BUGS` is 5 bits (`BUG_*` in [`system_pkg.sv`](system_pkg.sv)). With `BUGS` = 0 every signal is
a plain wire. Only testbenches change it.

| Bit | In | Planted problem |
|---:|---|---|
| 0 | `system` | `row_tile[1]` and `row_tile[0]` swapped on the way to the cluster |
| 1 | `system` | `load_sel[1]` tied low on the way to the cluster |
| 2 | `system` | The hostlink's `done` taken from the cluster's `busy` |
| 3 | `system_cluster` | The row read data of tiles 0 and 1 swapped on the way to the cluster (2 tiles or more) |
| 4 | `system_cluster` | Every tile gets tile 0's first flip-flop row |

## Numbers

Measured on 2026-12-05, the clock speeds, slowest paths and cell counts on 2026-12-06. No planted bug. `make` commands run in the main directory. The design
is the tile's accumulator, `acc_checked`, split over 2 tiles (`acc2`) and 3 tiles (`acc3`) by the
compiler.

**system_cluster**, driven directly on the cluster's host side.

| | Value | From |
|---|---:|---|
| Clocks per simulated cycle, `acc2` | 92: 53 running, 39 host I/O | `make perf` (`acc_random_test`) |
| Same, `acc3` | 100: 61 running, 39 host I/O | `make perf` |
| Clock speed, 2 tiles, placed and routed (estimate) | 152.5 to 156.4 MHz | `make fmax-system-cluster`, 2 seeds, 2026-12-06 |
| Slowest path, seed 1 | 6.39 ns: a bank block RAM output of tile 0 into its read register in `tile_read` | `make fmax-system-cluster` |
| Cells, 2 tiles | 6,404 LUT4, 4,336 flip-flops, 28 block RAMs (DP16KD) | `make fmax-system-cluster` (Yosys `synth_ecp5`) |
| Longest path between registers, 2 tiles | 10 gates | `make depth` |

Before the tiles left the cluster, the cluster with 2 tiles inside placed and routed at 157.3
and 160.2 MHz. `system_cluster`, the same logic, gave 153.8 and 161.9 MHz right after (both
2026-12-05): -2.3% and +1.1%, within the spread between seeds. The table's values are from
2026-12-06, after the cluster's error handling changed.

**system**, `DEPTH` = 16. Per simulated cycle the host sends 12 `WRITE`s, one `RUN` of 1 and 8 `READ`s on `acc2`.

| | Value | From |
|---|---:|---|
| Cluster clocks per simulated cycle, `acc2`, `RUN` of 1, host clock = cluster clock (10 ns) | 75.0: 53.0 running, 22.0 host I/O | `make perf` |
| Same, host clock 3x slower (30 ns) | 78.0: 53.0 running, 25.0 host I/O | `make perf` |
| Same, `acc3`, host clock 10 ns and 30 ns | 83.0 (61.0 + 22.0) and 87.0 (61.0 + 26.0) | `make perf` |
| `system_cluster` driven directly, for comparison | `acc2` 92 (53 + 39), `acc3` 100 (61 + 39) | `make perf` |
| Cluster clocks per simulated cycle inside one `RUN` of 100, inputs held | `acc2` 53.99, `acc3` 61.99, at both host clocks | `make perf` |
| Clock speed `cluster_clk`, 2 tiles, placed and routed (estimate) | 152.3 to 152.8 MHz | `make fmax-system`, 2 seeds, 2026-12-06 |
| Clock speed `host_clk`, same (estimate) | 197.4 to 220.6 MHz | `make fmax-system`, 2 seeds, 2026-12-06 |
| Slowest path (`cluster_clk`), seed 1 | 6.57 ns: a bank block RAM output of tile 1 into its read register in `tile_read` | `make fmax-system` |
| Cells, 2 tiles | 6,598 LUT4, 4,764 flip-flops, 28 block RAMs (DP16KD), 56 LUT RAMs | `make fmax-system` (Yosys `synth_ecp5`) |
| Time per simulated cycle at 152.3 MHz (estimate) | `acc2`: 492 ns with a `RUN` of 1, 354 ns inside a `RUN` of 100. `acc3`: 545 ns and 407 ns. `system_cluster` driven directly at its own 152.5 MHz: `acc2` 92 clocks = 603 ns, `acc3` 100 clocks = 656 ns | `make perf` x `make fmax` |
| Simulation speed of the testbench | About 11,000 to 16,000 cluster clocks per second | `make regress` logs |

The clock speed comes from nextpnr for a Lattice ECP5-85 (speed grade 8) with no I/O pads, so
paths to and from the ports are not counted. It is the tool's estimate, not a measurement on a
board. The `acc3` times use the clock speed of 2 tiles; 3 tiles were not placed and routed. Each
time uses the lower of 2 seeds.

The 22 clocks of host I/O on `acc2`: 12 `WRITE`s and 8 `READ`s go out one per clock, and
`done`, the executor leaving its `RUN` state and `start` take one each. Driven directly, the
`system_cluster` pays 39, because that host waits for each `READ`'s answer. Through the hostlink the
`READ`s are in flight together and the last answer is in before the next `RUN`. A host clock 3x
slower costs 3 to 4 clocks more: its commands arrive one per 3 cluster clocks, so a few of them
are not yet queued when the run ends. Inside one `RUN` of 100 only 1 clock per cycle is not running: the clock after `done`.

The system's `cluster_clk` (152.3 to 152.8 MHz) is about the same as `system_cluster` alone
(152.5 to 156.4 MHz) and below the hostlink alone (177 to 190 MHz). The slowest path is inside
a tile in both: a bank block RAM into `tile_read`. These estimates move by several percent when
a few LUTs change, as much as between seeds. On 2026-12-05, before the cluster's error handling
changed, the same two builds gave 146.0 to 148.8 MHz and 153.8 to 161.9 MHz.

## Run it

From the main directory of the repository:

```bash
tools/setup_tools.sh      # once: Yosys, Verilator, UVM into ~/tools
make lint                 # Verilator lint of system and system_cluster, 1, 2, 3 and 16 tiles, each planted bug
make regress              # UVM: tiles + cluster (row level, design level), then through the hostlink
make mutants              # 5 planted wiring bugs and a changed exchange entry: every one must be caught
make perf                 # clocks per simulated cycle, driven directly and through the hostlink
make fmax                 # clock speed of system and of system_cluster, 2 tiles, Lattice ECP5-85
make depth                # gates on the longest path into every register of system_cluster, 2 tiles
make help                 # every target
```

## Limits

- **No real soft CPU.** The controller in the testbench stands in for one. It sends commands
  as a CPU would and checks every result. No CPU runs code here.
- **No timing constraints between the clocks.** The synchronizers' paths are not constrained,
  so `make fmax` does not check them. Each clock's speed is for paths inside that clock.
- **Clock speed is an estimate.** Placed and routed by an open tool, not run on a board.
- **64 lanes only.** A hostlink result is one 64-bit row.
- **Toggle coverage leaves out `cycles[31:14]`.** Reaching bit 31 takes 2^31 simulated cycles,
  about 100 days of simulation (estimate). See [uvm/README.md](../uvm/README.md#coverage-model-systemenvsystem_coveragesv).

## Decisions

| Decision | Choice | Why |
|---|---|---|
| What the top level adds | Wires only, plus one `hostlink_reset` | The components are verified. Any logic here would need its own tests |
| Where the tiles are wired to the cluster | Here, in `system_cluster`, not inside the cluster | Each component compiles and is tested alone. Every connection between components lives at the top level |
| The cluster's reset | A third `hostlink_reset`, on `cluster_clk` | The cluster's reset is asynchronous. Released between two edges, its flip-flops could leave reset in different clocks |
| `ROW_LAT` | From `cluster_pkg::HOST_RD_LAT` | One number in one place |
| What decides pass or fail | The design's own RTL, 64 lanes, as on the tile and the cluster; plus a prediction of every link result | The system is right when the design runs right. The link checks catch what the design rows do not show, such as `cycles` |
| The controller | A UVM driver that runs the hostlink's command sequences | The design-level sequences of the tile run unchanged. See [uvm/README.md](../uvm/README.md) |
| Planted bugs | Wiring only: a tile number, a load kind, `done` between the hostlink and the cluster; a row's read data and a first flip-flop row between the cluster and the tiles | The components' own bugs are planted in their own testbenches. Here only the connections are new |

## Stages

- [x] 0. Specification
- [x] 1. RTL first pass and a smoke test
- [x] 2. UVM skeleton, one passing test
- [x] 3. Scoreboard and reference model
- [x] 4. Tests and assertions
- [x] 5. Coverage closure, planted bugs caught
- [x] 6. Measurements written into this page

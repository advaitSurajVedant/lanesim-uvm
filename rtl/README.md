# system

**The hostlink and the cluster wired together: a host on its own clock runs a compiled design on the tiles.**

This is the top-level RTL, not a part. Each part is tested on its own in its folder; the parts
are tested together in the top-level `uvm/`.

**State: RTL and a UVM testbench in which a controller runs the accumulator design through the
hostlink on the real cluster, compared with the design's own RTL. Placed and routed by an open
tool as an estimate; not run on a board.** What is tested, and how, is in
[uvm/README.md](../uvm/README.md).

## Why

The [hostlink](../hostlink/README.md) was verified against a model of the cluster, and the
[cluster](../cluster/README.md) with a host on its own ports. Neither showed that the two work
together on a real design, or what the host I/O costs then. Driven directly, the cluster spends
39 clocks per simulated cycle on host I/O for the accumulator split over 2 tiles (`make perf
SPLIT=2` in `cluster/`). Through the hostlink it spends 22 ([Numbers](#numbers)).

## Interface

![The system: a host, the hostlink, the cluster](../docs/img/system_blocks.svg)

| Signal | Direction | Bits | Meaning |
|---|---|---:|---|
| `host_clk` | in | 1 | The host's clock |
| `cluster_clk` | in | 1 | The cluster's clock |
| `rst_n` | in | 1 | Reset of both, active low, asynchronous. See [Reset](#reset) |
| `cmd_valid`, `cmd_ready` | in, out | 1, 1 | A command is taken on a `host_clk` edge where both are high |
| `cmd` | in | 93 | The command: `WRITE`, `RUN`, `READ`, `LOAD`, as the [hostlink](../hostlink/README.md#commands) defines them |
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

## Inside

| Module | Clock | Job |
|---|---|---|
| `system_pkg` | | The planted bugs |
| `hostlink` | Both | Commands in, results out. Drives the cluster's load port, row port and `start` |
| `hostlink_reset` | Cluster | A second copy: releases `rst_n` in step with `cluster_clk` for the cluster |
| `cluster` | Cluster | `TILES` tiles and the exchange |
| `system` | Both | Wires only. The signals between the hostlink and the cluster carry the cluster's port names |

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

## Numbers

Measured on 2026-12-05, `DEPTH` = 16, no planted bug. `make` commands run in the main directory. The design is the tile's accumulator,
`acc_checked`, split over 2 tiles (`acc2`) and 3 tiles (`acc3`) by the compiler. Per simulated
cycle the host sends 12 `WRITE`s, one `RUN` of 1 and 8 `READ`s on `acc2`.

| | Value | From |
|---|---:|---|
| Cluster clocks per simulated cycle, `acc2`, `RUN` of 1, host clock = cluster clock (10 ns) | 75.0: 53.0 running, 22.0 host I/O | `make perf` |
| Same, host clock 3x slower (30 ns) | 78.0: 53.0 running, 25.0 host I/O | `make perf` |
| Same, `acc3`, host clock 10 ns and 30 ns | 83.0 (61.0 + 22.0) and 87.0 (61.0 + 26.0) | `make perf` |
| The cluster driven directly, for comparison | `acc2` 92 (53 + 39), `acc3` 100 (61 + 39) | `make perf` in `cluster/` |
| Cluster clocks per simulated cycle inside one `RUN` of 100, inputs held | `acc2` 53.99, `acc3` 61.99, at both host clocks | `make perf` |
| Clock speed `cluster_clk`, 2 tiles, placed and routed (estimate) | 149.2 to 150.7 MHz | `make fmax`, 2 seeds |
| Clock speed `host_clk`, same (estimate) | 210.3 to 218.0 MHz | `make fmax`, 2 seeds |
| Slowest path (`cluster_clk`), seed 1 | 6.70 ns: a bank block RAM output of tile 1 into its read register in `tile_read` | `make fmax` |
| Cells, 2 tiles | 6,629 LUT4, 4,764 flip-flops, 28 block RAMs (DP16KD), 56 LUT RAMs | `make fmax` (Yosys `synth_ecp5`) |
| Time per simulated cycle at 149.2 MHz (estimate) | `acc2`: 503 ns with a `RUN` of 1, 362 ns inside a `RUN` of 100. `acc3`: 556 ns and 415 ns. The cluster driven directly at its own 157.3 MHz: `acc2` 92 clocks = 585 ns, `acc3` 100 clocks = 636 ns | `make perf` x `make fmax`; the direct numbers from `cluster/` |
| Simulation speed of the testbench | About 11,000 to 16,000 cluster clocks per second | `make regress` logs |

The clock speed comes from nextpnr for a Lattice ECP5-85 (speed grade 8) with no I/O pads, so
paths to and from the ports are not counted. It is the tool's estimate, not a measurement on a
board. The `acc3` times use the clock speed of 2 tiles; 3 tiles were not placed and routed. The
direct times use the lower of the cluster's 2 seeds (`make fmax` in `cluster/`).

The 22 clocks of host I/O on `acc2`: 12 `WRITE`s and 8 `READ`s go out one per clock, and
`done`, the executor leaving its `RUN` state and `start` take one each. Driven directly, the
cluster pays 39, because that host waits for each `READ`'s answer. Through the hostlink the
`READ`s are in flight together and the last answer is in before the next `RUN`. A host clock 3x
slower costs 3 to 4 clocks more: its commands arrive one per 3 cluster clocks, so a few of them
are not yet queued when the run ends. Inside one `RUN` of 100 only 1 clock per cycle is not running: the clock after `done`.

The system's `cluster_clk` (149 to 151 MHz) is below the cluster alone (157 to 160 MHz, `make
fmax` in `cluster/`) and the hostlink alone (177 to 190 MHz). The slowest path is inside a
tile. A likely cause, not measured: the hostlink's logic in the same device leaves the tiles'
paths routed farther.

## Run it

From the main directory of the repository:

```bash
tools/setup_tools.sh      # once: Yosys, Verilator, UVM into ~/tools
make lint                 # Verilator lint with 1, 2, 3 and 16 tiles, and with each planted bug
make regress              # UVM: every test on acc2 and acc3
make mutants              # planted wiring bugs, one build each: every one must be caught
make perf                 # cluster clocks per simulated cycle, 2 host clocks, 2 and 3 tiles
make fmax                 # clock speed of both clocks with 2 tiles on a Lattice ECP5-85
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
| What the top level adds | Wires only, plus one `hostlink_reset` | Both parts are verified. Any logic here would need its own tests |
| The cluster's reset | A third `hostlink_reset`, on `cluster_clk` | The cluster's reset is asynchronous. Released between two edges, its flip-flops could leave reset in different clocks |
| `ROW_LAT` | From `cluster_pkg::HOST_RD_LAT` | One number in one place |
| What decides pass or fail | The design's own RTL, 64 lanes, as on the tile and the cluster; plus a prediction of every link result | The system is right when the design runs right. The link checks catch what the design rows do not show, such as `cycles` |
| The controller | A UVM driver that runs the hostlink's command sequences | The design-level sequences of the tile run unchanged. See [uvm/README.md](../uvm/README.md) |
| Planted bugs | Wiring only: a tile number, a load kind, `done` | The parts' own bugs are planted in their own testbenches. Here only the connection is new |

## Stages

- [x] 0. Specification
- [x] 1. RTL first pass and a smoke test
- [x] 2. UVM skeleton, one passing test
- [x] 3. Scoreboard and reference model
- [x] 4. Tests and assertions
- [x] 5. Coverage closure, planted bugs caught
- [x] 6. Measurements written into this page

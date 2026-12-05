# system

**The hostlink and the cluster wired together: a host on its own clock runs a compiled design on the tiles.**

**State: RTL and a UVM testbench: tests, assertions, coverage closed, planted bugs caught. Not yet measured.** What will be tested, and how, is in
[uvm/README.md](uvm/README.md).

## Why

The [hostlink](../hostlink/README.md) was verified against a model of the cluster, and the
[cluster](../cluster/README.md) with a host on its own ports. Neither showed that the two work
together on a real design, or what the host I/O costs then. Driven directly, the cluster spends
39 clocks per simulated cycle on host I/O for the accumulator split over 2 tiles (`make perf
SPLIT=2` in `../cluster`). Through the hostlink the `READ`s can be in flight together.

## Interface

![The system: a host, the hostlink, the cluster](docs/img/blocks.svg)

| Signal | Direction | Bits | Meaning |
|---|---|---:|---|
| `host_clk` | in | 1 | The host's clock |
| `cluster_clk` | in | 1 | The cluster's clock |
| `rst_n` | in | 1 | Reset of both, active low, asynchronous. See [Reset](#reset) |
| `cmd_valid`, `cmd_ready` | in, out | 1, 1 | A command is taken on a `host_clk` edge where both are high |
| `cmd` | in | 93 | The command: `WRITE`, `RUN`, `READ`, `LOAD`, as the [hostlink](../hostlink/README.md#commands) defines them |
| `rsp_valid`, `rsp_ready` | out, in | 1, 1 | A result is taken on a `host_clk` edge where both are high |
| `rsp` | out | 64 | The result: a row for a `READ`, `{31'b0, error, cycles}` for a `RUN` |

Everything else is the hostlink's and the cluster's. This part owns only the wiring.

| Parameter | Default | Meaning |
|---|---:|---|
| `TILES` | 2 | Tiles in the cluster, 1 to 16 |
| `LANES` | 64 | Must be 64: a result of the hostlink is one row |
| `PROG_DEPTH` | 1,024 | Instructions per tile |
| `XCHG_DEPTH` | 1,024 | Entries in the exchange table |
| `DEPTH` | 16 | Words in each hostlink FIFO |
| `BUGS` | 0 | One bit per planted wiring bug (`system_pkg`). Only testbenches change it |

The hostlink's `ROW_LAT` is set from the cluster's `cluster_pkg::HOST_RD_LAT` (5), so the two
cannot disagree.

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

After a reset in traffic every queued command and result is gone, a `RUN` stops, and the
cluster's `error`, `cycles`, table length and first flip-flop rows are 0. The cluster's
memories keep their contents. A host must load the design again (the table length and the
first flip-flop rows are lost), and the design's flip-flop rows hold whatever the last run left.
The testbench then runs 2 simulated cycles with the design's own reset input high in every lane.

## Numbers

Not measured yet. To be measured: cluster clocks per simulated cycle of the accumulator split over
2 and 3 tiles, with the host clock equal to the cluster clock and 3x slower, per `RUN` of 1 and
inside one `RUN` of 100 (`make perf`); clock speed of both clocks (`make fmax`).

## Run it

```bash
../tools/setup_tools.sh   # once: Yosys, Verilator, UVM into ~/tools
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
- **`LANES` is 64 only.** A hostlink result is one 64-bit row.

## Decisions

| Decision | Choice | Why |
|---|---|---|
| What this part adds | Wires only, plus one `hostlink_reset` | Both parts are verified. Any logic here would need its own tests |
| The cluster's reset | A third `hostlink_reset`, on `cluster_clk` | The cluster's reset is asynchronous. Released between two edges, its flip-flops could leave reset in different clocks |
| `ROW_LAT` | From `cluster_pkg::HOST_RD_LAT` | One number in one place |
| What decides pass or fail | The design's own RTL, 64 lanes, as on the tile and the cluster; plus a prediction of every link result | The system is right when the design runs right. The link checks catch what the design rows do not show, such as `cycles` |
| The controller | A UVM driver that runs the hostlink's command sequences | The design-level sequences of the tile run unchanged. See [uvm/README.md](uvm/README.md) |
| Planted bugs | Wiring only: a tile number, a load kind, `done` | The parts' own bugs are planted in their own testbenches. Here only the connection is new |

## Stages

- [x] 0. Specification
- [x] 1. RTL first pass and a smoke test
- [x] 2. UVM skeleton, one passing test
- [x] 3. Scoreboard and reference model
- [x] 4. Tests and assertions
- [x] 5. Coverage closure, planted bugs caught
- [ ] 6. Measurements written into this page

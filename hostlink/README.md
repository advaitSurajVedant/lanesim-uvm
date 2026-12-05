# hostlink

**Lets a host on its own clock queue work for the [cluster](../cluster/README.md) and collect the results.**

**State: RTL and a UVM testbench against a model of the cluster. Synthesized, and placed and routed
by an open tool as an estimate; not run on a board. Not yet run with the real cluster.** What is tested, and how, is in
[uvm/README.md](uvm/README.md).

## Why

Today the host drives a tile's ports directly. That has two costs:

| Cost | Size |
|---|---|
| The tile waits while the host writes inputs and reads outputs | 24 of 72 clocks per simulated cycle on the example design (33%) |
| The host must run on the tile's clock | A real host (Ethernet, USB, a soft CPU) has its own clock |

With the hostlink the host queues commands in one FIFO and collects results from another. Each
side keeps its own clock.

## Interface

![The hostlink between a host and the cluster](docs/img/blocks.svg)

### Host side (host clock)

| Signal | Direction | Bits | Meaning |
|---|---|---:|---|
| `host_clk` | in | 1 | The host's clock |
| `cmd_valid`, `cmd_ready` | in, out | 1, 1 | A command is taken on a clock where both are high |
| `cmd` | in | 93 | The command |
| `rsp_valid`, `rsp_ready` | out, in | 1, 1 | A result is taken on a clock where both are high |
| `rsp` | out | 64 | The result |

The handshake is the valid/ready rule of AXI-Stream, so an AXI port can wrap it later.

### Commands

One command is 93 bits: `{op[1:0], tile[3:0], addr[11:0], data[74:0]}`.

| `op` | Name | The cluster does | The host gets back |
|---:|---|---|---|
| 0 | `WRITE` | Writes `data[63:0]` to row `addr[10:0]` of tile `tile` | Nothing |
| 1 | `RUN` | Runs one simulated cycle on every tile | `{31'b0, error, cycles[31:0]}` |
| 2 | `READ` | Reads row `addr[10:0]` of tile `tile` | The 64-bit row |
| 3 | `LOAD` | Loads one word of the compiled design: kind `addr[11:10]`, address `addr[9:0]`, word `data` | Nothing |

`addr[10:0]` of `WRITE` and `READ` is a row field as the [tile](../tile/README.md#rows-and-lanes)
defines it. The kinds of `LOAD` are the cluster's [load kinds](../cluster/README.md#loading).
`addr[11]` of a `WRITE` or `READ`, `data[74:64]` of a `WRITE` and every field but `op` of a
`RUN` are not used. Results come back in the order of their commands.

### Cluster side (cluster clock)

| Signal | Direction | Bits | Meaning |
|---|---|---:|---|
| `cluster_clk` | in | 1 | The cluster's clock |
| The [cluster's ports](../cluster/README.md#interface) except `clk` and `rst_n` | the other way | | Same names and widths |

The hostlink drives the load port, the row port and `start`. It waits for `row_rvalid` after a
read and for `done` after a start. The result of a `RUN` is `error` and `cycles` as they are on
the clock where `done` is high. The hostlink touches the cluster only while `busy` is low. It
counts on the cluster to answer every `row_re` with `row_rvalid`, also for a tile at or above
`TILES`: see [Open decisions](#open-decisions).

### Reset

One reset input, `rst_n`, active low and asynchronous. The hostlink releases it in step with
each clock, so both sides always leave reset empty. After a reset during traffic the commands
and results that were queued are gone. `cmd_ready` and `rsp_valid` stay low until that side's
reset is released, on the second clock edge after `rst_n` goes high. The hostlink does not
reset the cluster.

## Inside

| Module | Clock | Job |
|---|---|---|
| `hostlink_pkg` | | The command and its fields, the op codes, the planted bugs |
| `hostlink_reset` | Destination | Releases the reset in step with one clock, through 2 flip-flops |
| `hostlink_sync` | Destination | Carries one Gray-coded pointer across, through 2 flip-flops |
| `hostlink_fifo` | Both | Dual-clock FIFO, valid/ready on each side, 16 deep (a parameter). Registered `full` and `empty`, from Gray codes compared |
| `hostlink_exec` | Cluster | Takes one command, drives the cluster for one clock, waits for the answer, queues the result |
| `hostlink` | Both | The two FIFOs, the two resets and the executor. No logic of its own |

### How a pointer crosses clocks

![A FIFO pointer crossing from one clock to the other](docs/img/crossing.svg)

Only one bit of a Gray-coded pointer changes per step. So a pointer sampled in the middle of a
change is either the old value or the new one, never a value that was not there. A pointer that
arrives late makes the FIFO look fuller to the writer and emptier to the reader, never the other
way.

The executor has four states: `IDLE` (take a command while `busy` is low), `READ` (wait for
`row_rvalid`), `RUN` (wait for `done`) and `PUSH` (wait for room in the result FIFO). A result
goes into the result FIFO on the clock it arrives if there is room. If not, the executor holds
it and takes no command, so a full result FIFO stalls the link and never loses a result.
`WRITE` and `LOAD` take one cluster clock each, back to back.

## Numbers

Measured on 2026-12-04, with `DEPTH = 16` and no planted bug.

| | Value | From |
|---|---:|---|
| LUTs | 175 | `make synth` (Yosys `synth_xilinx`, AMD 7 series) |
| Flip-flops | 247 | `make synth` |
| LUTRAM, the two FIFO memories | 27 `RAM32M` | `make synth` |
| Longest path between registers | 13 gates, into the result FIFO's `full` | `make depth` (unit delay per gate, not timing) |
| Clock speed, placed and routed (estimate) | `cluster_clk` 191 to 193 MHz, `host_clk` 207 to 213 MHz | `make fmax`, 2026-12-05, 2 seeds |
| Slowest path (`cluster_clk`) | a flip-flop, the command FIFO read, several LUTs, a flip-flop: 5.18 ns | `make fmax` |

The clock speed comes from nextpnr for a Lattice ECP5-85 (speed grade 8) with no I/O pads, so paths to and from the ports are not counted. It is the tool's estimate, not a measurement on a board.
| `READ` latency, command taken to result taken, host idle, 1:1 clocks | 12 host clocks | `make perf` |
| The same, host clock 4 times slower / 4 times faster | 5 / 35 host clocks | `make perf` |
| Cluster clocks per simulated cycle, example design's host work, runs of 48 clocks | 97: 48 busy, 49 for 6 writes and 8 reads | `make perf` |
| The same with the host on the tile's ports | 72: 48 running, 24 for the writes and reads | The table under [Why](#why) |

The example design's host work is 6 row writes, `RUN` and 8 row reads per simulated cycle. The
model of the cluster stands in for the cluster here. Its runs last 48 clocks, as the tile's run
of the example design does.

## Run it

```bash
../tools/setup_tools.sh   # once: Yosys, Verilator, UVM into ~/tools
make lint                 # Verilator lint of the RTL
make regress              # UVM: every test against the cluster model
make mutants              # planted bugs, one build each: every one must be caught
make perf                 # latency and clocks per simulated cycle at 4 clock ratios
make synth                # LUTs, flip-flops, LUTRAM
make fmax                 # clock speed on a Lattice ECP5-85 (place and route)
make depth                # gates on the longest path into every register
make help                 # every target
```

## Limits

- **One command at a time.** A `READ` costs 5 cluster clocks: 1 to drive it, 3 for the row to
  come back, 1 to queue it. 8 reads cost 40 clocks, where the host on the tile's ports reads one
  row per clock. So the cluster waits 49 clocks per simulated cycle on the example design, not
  24. What the hostlink gives is that the host no longer runs on the cluster's clock.
- **Tested against a model of the cluster only.** The real cluster takes the model's place in stage 7.
- **Clock speed is an estimate.** Placed and routed by an open tool, not run on a board. The timing
  constraints for the synchronizers are still not written, so the paths between the two clocks are not checked.

## Decisions

| Decision | Choice | Why |
|---|---|---|
| Handshake | valid/ready | The AXI-Stream rule |
| Clock crossing | Gray pointers through 2 flip-flops | See above |
| FIFO depth | 16, a parameter | Tests reach full and empty quickly |
| `RUN` | One simulated cycle per command | The smallest state machine |
| Loading the design | A fourth command, `LOAD` | The host needs no port on the cluster clock |
| Naming a tile | A tile field in every command | A command stands alone. The link keeps no state between commands |
| Reset | One input for both sides | A FIFO with one side reset and the other not is in no defined state |
| The cluster in the testbench | A small model first, then the real cluster | The link is verified on its own first |

## Open decisions

| Decision | Options |
|---|---|
| Reads in flight | One at a time, as built: 49 cluster clocks of I/O per simulated cycle. Or several `READ`s in flight, one per clock, results queued in order: about 21 (an estimate, not built) |
| A read of a tile at or above `TILES` | The cluster answers it with `row_rvalid` (the model does, with 0). Or the hostlink gives up after a timeout. As built, the hostlink would wait forever if no answer came |

## Stages

- [x] 0. Specification
- [x] 1. RTL first pass and a smoke test
- [x] 2. UVM skeleton, one passing test
- [x] 3. Cluster model and scoreboard
- [x] 4. Tests and assertions
- [x] 5. Coverage closure, planted bugs caught
- [x] 6. Measurements written into this page
- [ ] 7. The real cluster in place of the model

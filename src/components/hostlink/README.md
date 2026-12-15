# hostlink

**Lets a host on its own clock queue work for the [cluster](../cluster/README.md) and collect the results.**

**State: RTL and a UVM testbench against a model of the cluster. Synthesized, and placed and routed
by an open tool as an estimate; not run on a board. The [register front-end](#register-front-end-hostlink_regs)
for a CPU: RTL and a UVM testbench with a bus agent in place of the CPU; synthesized, placed and
routed. Run with the real cluster in the
[top-level tests](../../uvm/README.md).** What is tested, and how, is in
[uvm/README.md](uvm/README.md).

## Why

Without the hostlink the host drives a tile's ports directly. That has two costs:

| Cost | Size |
|---|---|
| The tile waits while the host writes inputs and reads outputs | 26 of 74 clocks per simulated cycle on the example design (35%), `make perf` in `../tile` |
| The host must run on the tile's clock | A real host (Ethernet, USB, a soft CPU) has its own clock |

With the hostlink the host queues commands in one FIFO and collects results from another. Each
side keeps its own clock. The hostlink keeps several `READ`s in flight, so on the same work the
cluster waits 17 clocks per simulated cycle, not 26 (`make perf`, [Numbers](#numbers)). One `RUN`
command runs many simulated cycles.

## Interface

![The hostlink between a CPU, through its register front-end hostlink_regs, and the cluster](docs/img/blocks.svg)

### Host side (host clock)

A host drives these ports directly, or a CPU drives them through the
[register front-end](#register-front-end-hostlink_regs).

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
| 1 | `RUN` | Runs N = `data[31:0]` simulated cycles on every tile, back to back. Stops early after a cycle that ends with `error` high | One result for the whole `RUN`: `{31'b0, error, cycles[31:0]}` as they are on the clock of its last `done` |
| 2 | `READ` | Reads row `addr[10:0]` of tile `tile` | The 64-bit row |
| 3 | `LOAD` | Loads one word of the compiled design: kind `addr[11:10]`, address `addr[9:0]`, word `data` | Nothing |

`addr[10:0]` of `WRITE` and `READ` is a row field as the [tile](../tile/README.md#rows-and-lanes)
defines it. The kinds of `LOAD` are the cluster's [load kinds](../cluster/README.md#loading).
`addr[11]` of a `WRITE` or `READ`, `data[74:64]` of a `WRITE`, and every field but `op` and
`data[31:0]` of a `RUN` are not used. Results come back in the order of their commands.

The widths follow two constants of `hostlink_pkg`: `TILE_W` (4 tile bits) and `ROW_AW` (row
address bits, 10 by default). They must be the cluster's and the tile's. The hostlink imports
neither package, so `system` at the [top level](../../rtl/README.md#system-interface) checks them
at build time. Every width on this page is at the default `ROW_AW` = 10.

`ROW_AW` is a choice of the build: it takes the macro `LANESIM_AW`, the same macro that sets the
tile's `AW`, and is 10 without it. `make AW=<n> <target>` passes the macro to Verilator and to
Yosys and builds under `build/aw<n>/`; without `AW`, or with `AW=10`, every path and command is
the one on this page. The machine allows 10 to 12 (the tile's build-time check).

| Width | Name | `AW` 10 | `AW` 11 | `AW` 12 |
|---|---|---:|---:|---:|
| A row field, `addr` of a `WRITE` or `READ` | `ROWF_W` = `ROW_AW` + 1 | 11 | 12 | 13 |
| A load address | `LADDR_W` = `ROW_AW` | 10 | 11 | 12 |
| `addr` | `ADDR_W` = 2 + `LADDR_W` | 12 | 13 | 14 |
| `data` | `DATA_W` = 20 + 5 x `ROWF_W` | 75 | 80 | 85 |
| `cmd` | `CMD_W` = 2 + `TILE_W` + `ADDR_W` + `DATA_W` | 93 | 99 | 105 |
| Bits of `CMD2` held | `DATA_W` - 64 | 11 | 16 | 21 |

Every register field position stays where it is: the largest, `ROW_AW` 12, needs a row field of
13 of the 16 bits, a load address of 12 of 18 and data of 85 of 96.

`make synth AW=<n>`, 2026-12-09 (LUTs, flip-flops, `RAM32M`):

| `AW` | `hostlink` | `hostlink_regs` | The two together |
|---:|---|---|---|
| 10 | 318, 428, 38 | 106, 94, 0 | 409, 594, 38 |
| 11 | 327, 446, 39 | 109, 100, 0 | 415, 618, 39 |
| 12 | 333, 464, 40 | 113, 106, 0 | 419, 642, 40 |

A `RUN` of N = 0 starts nothing. It answers with `error` and `cycles` as they are once the
`READ`s before it have been answered. A `RUN` with `error` already high still runs one cycle,
then stops.

### Cluster side (cluster clock)

| Signal | Direction | Bits | Meaning |
|---|---|---:|---|
| `cluster_clk` | in | 1 | The cluster's clock |
| The [cluster's ports](../cluster/README.md#interface) except `clk` and `rst_n` | the other way | | Same names and widths |

The hostlink drives the load port, the row port and `start`, all from registers. It keeps
these rules:

| # | Rule |
|---|---|
| 1 | Commands reach the cluster in command order, at most one per cluster clock, only while `busy` is low |
| 2 | A `READ` is issued without waiting for the answer of the `READ` before it. The cluster answers every `row_re` with `row_rvalid` `HOST_RD_LAT` = 5 clocks later, in order, so results stay in command order. Answers are matched by `row_rvalid` and a count of `READ`s in flight, not by counting clocks. An answer while no `READ` is in flight is ignored |
| 3 | A `READ` or a `RUN` is issued only if it can reserve a slot in the return buffer: results not yet in the result FIFO (in flight plus in the buffer) < `RB_DEPTH` = 8. The slot is freed when the result goes into the result FIFO. So every result has a place and none is lost |
| 4 | `RUN` is a barrier: it is issued only when no `READ` is in flight. Each next `start` comes on the clock after `done`. After each `done` the `RUN` stops if `error` is high. Nothing else is issued during a `RUN` |
| 5 | `WRITE` goes one per clock, also while `READ`s are in flight, also in the clock before `start` |
| 6 | `LOAD` is a barrier too: it is issued only when no `READ` is in flight and no `WRITE` was issued in the last `ROW_LAT` clocks. `LOAD_FF_BASE` changes how the cluster translates a row address. With this rule the link does not depend on the clock in which the cluster takes that value for an access already in its row port |
| 7 | After reset the hostlink issues nothing for `ROW_LAT` + 1 clocks, so the answer to a `READ` from before the reset cannot be taken for a new `READ` |

The cluster answers every `row_re`, also for a tile at or above `TILES` (with 0), so a `READ`
always gets its result.

| Parameter | Default | Meaning |
|---|---:|---|
| `DEPTH` | 16 | Words in each FIFO, a power of two |
| `ROW_LAT` | 5 | The cluster's `HOST_RD_LAT`. The hostlink does not import the cluster's package. Used by rules 6 and 7 only |
| `BUG` | 0 | One bit per planted bug (`hostlink_pkg`). Only testbenches change it. See [uvm/README.md](uvm/README.md) |

### Reset

One reset input, `rst_n`, active low and asynchronous. The hostlink releases it in step with
each clock, so both sides always leave reset empty. After a reset during traffic the commands
and results that were queued are gone. `cmd_ready` and `rsp_valid` stay low until that side's
reset is released, on the second clock edge after `rst_n` goes high. Then the executor waits
`ROW_LAT` + 1 cluster clocks more (rule 7). The hostlink does not reset the cluster. A run that
was in progress keeps `busy` high, and the executor waits for it. The rest of an interrupted
`RUN` is dropped.

## Register front-end: `hostlink_regs`

A bus slave with 32-bit registers in front of the host side, for a CPU. It is a module beside
`hostlink`, not inside it: the top level wires the CPU's bus to `hostlink_regs` and
`hostlink_regs` to the host side above. A host that drives the 93-bit port directly does not
use it. All of it runs on `host_clk`.

### Bus side

| Signal | Direction | Bits | Meaning |
|---|---|---:|---|
| `host_clk` | in | 1 | The host side's clock |
| `rst_n` | in | 1 | Active low, asynchronous, released in step with `host_clk` (the top level provides that) |
| `bus_valid` | in | 1 | A transfer is asked for. The master holds it, with address, data and byte enables, until `bus_ready` |
| `bus_ready` | out | 1 | The transfer ends in this clock |
| `bus_addr` | in | 32 | Only bits 4:2 are decoded |
| `bus_wdata` | in | 32 | Write data |
| `bus_wstrb` | in | 4 | `0000` is a read, `1111` a write. Any other value is ignored and answered at once |
| `bus_rdata` | out | 32 | Valid in the clock of `bus_ready`. 0 for a write |
| `cmd_valid`, `cmd_ready`, `cmd` | out, in, out | 1, 1, 93 | To the hostlink's host side |
| `rsp_valid`, `rsp_ready`, `rsp` | in, out, in | 1, 1, 64 | From the hostlink's host side |
| `SIZES` (parameter) | | 32 | The value a read of `SIZES` returns. Default 0. The hostlink does not know its meaning; the top level sets it |
| `BUG` (parameter) | | 14 | Planted bugs; bits 9 to 13 are in this block (`hostlink_pkg`). 0 = none |

A transfer is taken on a rising edge of `host_clk` where `bus_valid` and `bus_ready` are both
high. These are the names and the rule of the CPU's master port.

### Registers

The field positions are fixed and sized for the largest machine, so one program serves every
machine. The registers hold, and pass on, only the low bits the machine uses.

| Offset | Name | Read | Write |
|---|---|---|---|
| `0x00` | `CMD0` | Data bits 31:0 as held | Data bits 31:0 |
| `0x04` | `CMD1` | Data bits 63:32 as held | Data bits 63:32 |
| `0x08` | `CMD2` | Data bits 95:64 as held | Data bits 95:64 |
| `0x0C` | `CMD3` | The fields last pushed, in place | Push: op in 31:30, tile in 29:20, addr in 19:0. The command goes to the command FIFO. The transfer waits until the FIFO takes it |
| `0x10` | `STATUS` | Bit 0: a result waits (`rsp_valid`). Bit 1: the command FIFO has room (`cmd_ready`). Bits 31:2: 0 | Ignored |
| `0x14` | `RSP0` | Result bits 31:0. Waits until a result waits. Does not take it | Ignored |
| `0x18` | `RSP1` | Result bits 63:32. Waits until a result waits, and takes it | Ignored |
| `0x1C` | `SIZES` | The parameter `SIZES` | Ignored |

`bus_addr` bits 31:5 and 1:0 are not decoded, so the 8 offsets repeat every 32 bytes. Every
offset is in use. `CMD0` to `CMD3` are 0 after reset. A store to `CMD0`, `CMD1` or `CMD2`
changes nothing that is queued.

| `CMD3` field | Bits | A `LOAD` | A `WRITE` or `READ` |
|---|---|---|---|
| op | 31:30 | 3 | 0 or 2 |
| tile | 29:20 | The tile | The tile |
| addr | 19:0 | Kind in 19:18, address in 17:0 | Row field in 15:0 |

The push sends the [command](#commands) `{op, tile, addr, data}`:

| Command field | From |
|---|---|
| `op` | `CMD3` 31:30 |
| `tile` | The low `TILE_W` bits of `CMD3` 29:20 |
| `addr` of a `LOAD` | `{CMD3 19:18, the low LADDR_W bits of CMD3 17:0}` |
| `addr` of any other op | The low `ROWF_W` bits of `CMD3` 15:0, zero above |
| `data` | The low `DATA_W` bits of `{CMD2, CMD1, CMD0}` |

A bit the command does not take is not held and reads 0. So `CMD2` holds `DATA_W` - 64 = 11
bits, and `CMD3` reads back the bits of the last push that went into its command, at their
place in `CMD3`: op, the low `TILE_W` bits of the tile, and for a `LOAD` bits 19:18 and the
low `LADDR_W` bits, for any other op the low `ROWF_W` bits. The build stops if a width of the
machine does not fit its field: `TILE_W` above 10, `LADDR_W` above 18, `ROWF_W` above 16,
`DATA_W` above 96.

So a `READ` is one store (`CMD3`), a `RUN` two (`CMD0`, `CMD3`), a `WRITE` three (`CMD0`,
`CMD1`, `CMD3`). A `LOAD` is four for an instruction, three for a copy entry and two for a
first flip-flop row or a length; the [firmware](../../fw/README.md) counts on the cluster
ignoring the data bits above each word, which [it does](../cluster/README.md#loading). A
store that would not change a register can be left out. A result is one or two loads:
`RSP0`, then `RSP1`. A `RUN` result needs only `RSP1` for `error` (bit 0 of `RSP1`).

### Timing

| Transfer | `bus_ready` | Also in that clock |
|---|---|---|
| `CMD3` write | `cmd_ready` | `cmd_valid` is high in every clock of the transfer. The push and the end of the transfer are the same edge, so one push per transfer |
| `RSP0` read | `rsp_valid` | `bus_rdata` = `rsp[31:0]` |
| `RSP1` read | `rsp_valid` | `rsp_ready` is high in every clock of the transfer. The take and the end of the transfer are the same edge, so one take per transfer |
| Any other | 1 | |

A transfer that does not wait takes one clock. A waiting transfer ends in the first clock in
which the FIFO has room or a result waits. While `rst_n` is low, and in the first clock after it
rises, `bus_ready`, `cmd_valid` and `rsp_ready` are low; a transfer asked for then waits.
`hostlink_regs` holds no transfer in a register, so a reset during a waiting push or read leaves
nothing half done: the push or take either happened on an edge before the reset or not at all.

`bus_ready`, `bus_rdata`, `cmd_valid`, `cmd` and `rsp_ready` are combinational. The paths through
the block:

| From | Through | To |
|---|---|---|
| `bus_valid`, `bus_addr[4:2]`, `bus_wstrb` | decode, `cmd_valid` | The command FIFO's write enable, write pointer, Gray pointer and `full` |
| `bus_wdata` | `cmd` | The command FIFO's memory |
| `bus_valid`, `bus_addr[4:2]`, `bus_wstrb` | decode, `rsp_ready` | The result FIFO's read pointer, Gray pointer and `empty` |
| `cmd_ready`, `rsp_valid` (registered in the FIFOs) | decode | `bus_ready` |
| `rsp` (the result FIFO's memory, read at its read pointer) | read mux | `bus_rdata` |

`cmd_valid` does not depend on `cmd_ready`, and `rsp_ready` not on `rsp_valid`, so there is no
loop. A CPU whose bus outputs and inputs are registers adds one register at each end of these
paths; the clock speed below is measured that way.

## Inside

| Module | Clock | Job |
|---|---|---|
| `hostlink_pkg` | | The command and its fields, the op codes, `RB_DEPTH`, the planted bugs of `hostlink` and `hostlink_regs` |
| `hostlink_reset` | Destination | Releases the reset in step with one clock, through 2 flip-flops |
| `hostlink_sync` | Destination | Carries one Gray-coded pointer across, through 2 flip-flops |
| `hostlink_fifo` | Both | Dual-clock FIFO, valid/ready on each side, 16 deep (a parameter). Registered `full` and `empty`, from Gray codes compared |
| `hostlink_exec` | Cluster | Issues commands in order on the cluster's ports by rules 1 to 7. Counts `READ`s in flight and reserved slots. Runs a `RUN` of N cycles |
| `hostlink_rbuf` | Cluster | The return buffer: a single-clock FIFO of 8 results of 64 bits, between the cluster's answers and the result FIFO. Never written when full, since every write has a reserved slot |
| `hostlink` | Both | The two FIFOs, the two resets, the executor and the return buffer. No logic of its own |
| `hostlink_regs` | Host | The register front-end for a CPU's bus: `CMD0` to `CMD3`, the mapping of `CMD3` to the command, the decode, the read mux. A module beside `hostlink`, wired to it by the top level |

### How a pointer crosses clocks

![A FIFO pointer crossing from one clock to the other](docs/img/crossing.svg)

Only one bit of a Gray-coded pointer changes per step. So a pointer sampled in the middle of a
change is either the old value or the new one, never a value that was not there. A pointer that
arrives late makes the FIFO look fuller to the writer and emptier to the reader, never the other
way.

### The executor

Commands from the command FIFO first go into two registers, `head` and `spare`. The executor
decides from `head` alone. It takes a word from the FIFO whenever `spare` is empty, so the FIFO's
read and the decision fall in different clocks. Commands still move one per clock; the cost is
1 clock of latency.

The executor has three states: `IDLE` (issue the command in `head` if its rule allows), `RUN`
(wait for `done`, then start again or end) and `RUN0` (write the result of a `RUN` of N = 0 one
clock after it is issued, so the `error` of a `WRITE` or `LOAD` right before it is seen). Four
counters hold the rules: `READ`s in flight, reserved slots, clocks since the last `WRITE` (for
`LOAD`) and clocks since reset. `row_rvalid` writes the row into the return buffer. The end of a
`RUN` writes `{31'b0, error, cycles}`. Only one of them can happen in a clock, since no `READ` is
in flight during a `RUN`. The oldest result in the buffer goes to the result FIFO on a clock
where that FIFO has room, and frees its slot.

A `READ` holds its slot for 7 cluster clocks when the result FIFO takes at once: 1 in the issue
register, 5 in the cluster, 1 in the buffer. 8 slots is the next power of two, and sustains one
`READ` per cluster clock: 1.00 cluster clock per `READ` in a burst of 100 (`make perf`). A full
result FIFO fills the buffer and then holds `READ` and `RUN` back. It never loses a result.

## Numbers

Measured on 2026-12-05, with `DEPTH = 16`, `ROW_LAT = 5` and no planted bug. Before is the
hostlink that handles one command at a time (commit `3d76490`); after is the one this page
specifies.

| | Before | After | From |
|---|---:|---:|---|
| LUTs | 175 | 318 | `make synth` (Yosys `synth_xilinx`, AMD 7 series) |
| Flip-flops | 247 | 428 | `make synth` |
| LUTRAM | 27 `RAM32M` | 38 `RAM32M` | `make synth` |
| Longest path between registers | 13 gates, into the result FIFO's `full` | 18 gates, into the count of starts left in a `RUN` (a 32-bit count down) | `make depth` (unit delay per gate, not timing) |
| Clock speed `cluster_clk`, placed and routed (estimate) | 191 to 193 MHz | 177 to 190 MHz | `make fmax`, 2 seeds |
| Clock speed `host_clk`, same | 207 to 213 MHz | 212 to 215 MHz | `make fmax`, 2 seeds |
| Slowest path (`cluster_clk`), seed 1 | a flip-flop, the command FIFO read, several LUTs, a flip-flop: 5.18 ns | the command FIFO read, the test for N = 0 of a `RUN`, into `spare`: 5.27 ns | `make fmax` |

The clock speed comes from nextpnr for a Lattice ECP5-85 (speed grade 8) with no I/O pads, so paths to and from the ports are not counted. It is the tool's estimate, not a measurement on a board.

The `head` and `spare` registers are there for the clock speed. Without them the decision
depends on the word read from the command FIFO, and that FIFO's `empty` depends on the decision:
`cluster_clk` 160 MHz on both seeds, below the tile's 164 to 165 MHz. With `head` alone: 163.5 to
163.7 MHz. Both registers cost 103 LUTs and 190 flip-flops (215 LUTs and 238 flip-flops without
them, `make synth`) and 1 cluster clock of latency. Measured on 2026-12-05.

Register front-end, measured on 2026-12-05 with the same tools and no planted bug.
`hostlink_regs_pair` (`syn/`) is `hostlink_regs` in front of `hostlink` with a register on every
bus port, as a CPU's bus has, so the paths through `hostlink_regs` start and end at a register.
Those 72 bus registers are counted in its flip-flops.

| | `hostlink` | `hostlink_regs` | `hostlink_regs_pair` | From |
|---|---:|---:|---:|---|
| LUTs | 318 | 106 (version 1: 107) | 409 (version 1: 393) | `make synth` (AMD 7 series), 2026-12-08 |
| Flip-flops | 428 | 94: the 75 data bits of `CMD0` to `CMD2`, the 18 command bits of `CMD3`, `live` | 594 | `make synth`, 2026-12-08 |
| LUTs, ECP5 (LUT4) | 381 | | 476 | `make fmax` |
| Gates into the command FIFO's `full` | 10 | | 14 | `make depth` |
| Gates into the result FIFO's `empty` | 10 | | 14 | `make depth` |
| Clock speed `host_clk`, placed and routed (estimate) | 212 to 215 MHz | | 173 to 177 MHz | `make fmax`, 2 seeds |
| Clock speed `cluster_clk`, same | 177 to 190 MHz | | 184 to 190 MHz | `make fmax`, 2 seeds |
| Slowest path (`host_clk`), seed 1 | | | 5.66 ns: a register, a wide mux, a carry chain, a mux, a register; 2.45 ns logic, 3.21 ns routing | `make fmax` |

The combinational paths of `hostlink_regs` cost about 40 MHz of `host_clk`: 4 more gates in
front of each FIFO's flag. The tool's names after mapping do not say which register the slowest
path ends in; the gate counts point at the FIFO flags.

Performance, from `make perf` (`hostlink_perf_test`), 2026-12-05. The clock ratio is
f_host : f_cluster: 1:4 is a host clock of 40 ns and a cluster clock of 10 ns.

| | Ratio | Before | After |
|---|---|---:|---:|
| `READ` latency, command taken to result taken, host idle, in host clocks | 1:1 | 14 | 16 |
| | 1:4 | 6 | 6 |
| | 4:1 | 43 to 45 | 51 to 61 (mean 51.2) |
| | 10 ns : 13.7 ns | 16 to 17 | 19 to 20 |
| Cluster clocks per simulated cycle, the example design's host work, runs of 48 clocks | 1:1 | 113: 48 busy, 65 for the I/O | 65: 48 busy, 17 for the I/O |
| | 1:4, 4:1, 10 ns : 13.7 ns | 113 at each | 65 at each |
| Host clocks per simulated cycle, same work | 1:1 | 113.1 | 65.2 |
| | 1:4 | 28.4 | 16.4 |
| | 4:1 | 452.2 | 260.5 |
| | 10 ns : 13.7 ns | 154.9 | 89.2 |
| Cluster clocks per `READ`, a burst of 100 | 1:1, 4:1, 10 ns : 13.7 ns | 7 (by design, not measured) | 1.00 |
| | 1:4 | 7 (same) | 4.00: the host sends one command per host clock |
| Cluster clocks per simulated cycle inside one `RUN` of 100, runs of 48 clocks | all 4 | no such `RUN` | 50.0: 48 busy, 2 between runs |

Through `hostlink_regs`, from `make perf-regs` (`hostlink_regs_perf_test`), 2026-12-05. Measured again on 2026-12-08 with version 2 of the registers: every number the same (a `WRITE`, `RUN` and `READ` keep their 3, 2 and 1 stores). A bus
agent plays the CPU: back to back (a transfer every clock when nothing waits) and at the CPU's
pace (5 clocks per access). In host clocks; direct is the 93-bit port driven by the host, from
the table above.

| | Ratio | Direct | Back to back | 5 clocks per access |
|---|---|---:|---:|---:|
| Per `WRITE` (3 stores), a stream of 100 | 1:1, 1:4, 10 ns : 13.7 ns | | 3.00 | 15.0 |
| | 4:1 | | 3.54 (the FIFO fills) | 15.0 |
| Per `READ`, one at a time: push, then its result (1 store, 2 loads) | 1:1 | 16 (latency) | 18.0 | 26.0 |
| | 1:4 | 6 | 8.0 | 16.0 |
| | 4:1 | 51 to 61 | 52.0 | 60.0 |
| | 10 ns : 13.7 ns | 19 to 20 | 21.6 | 29.6 |
| Per `READ`, a stream of 100, up to 8 unread | 1:1, 1:4, 10 ns : 13.7 ns | | 3.0 to 3.2 | 15.0 |
| | 4:1 | | 6.9 | 15.1 |
| Per `RUN` of 1 with the same N, one at a time, runs of 1 cluster clock (1 store, 2 loads) | 1:1 | | 15.0 | 23.0 |
| | 1:4 | | 8.0 | 16.0 |
| | 4:1 | | 40.0 | 48.0 |
| | 10 ns : 13.7 ns | | 17.4 | 25.0 |
| Per simulated cycle, the example design's host work, runs of 48 clocks | 1:1 | 65.2 | 102.0 | 245.0 |
| | 1:4 | 16.4 | 54.0 | 230.0 |
| | 4:1 | 260.5 | 308.0 | 428.0 |
| | 10 ns : 13.7 ns | 89.2 | 124.0 | 264.4 |
| Cluster clocks per simulated cycle, same work | 1:1 | 65 | 102.0 | 245.0 |
| | 1:4 | 65 | 216.0 | 920.0 |
| | 4:1 | 65 | 77.0 | 107.0 |
| | 10 ns : 13.7 ns | 65 | 90.5 | 193.0 |

The program for a simulated cycle is 46 transfers: 6 `WRITE`s of 3 stores, a `RUN` of 2 stores
(`CMD0` held a row), 8 `READ`s of 1 store, then 9 results of 2 loads. It reads the results after
its pushes and before the next cycle, so the bus waits for the run and the `READ`s once per cycle;
the direct host sends the next cycle's commands while results come back. At the CPU's pace the
46 transfers cost 230 host clocks, more than the run itself, so the CPU's bus, not the hostlink,
sets the pace.

With the host on the tile's ports the example design costs 74 clocks per simulated cycle: 48
running, 26 for the I/O (`make perf` in `../tile`). Through the hostlink it costs 65.

The example design's host work is 6 row writes, `RUN` of 1 and 8 row reads per simulated cycle.
The model of the cluster stands in for the cluster here. Its runs last 48 clocks, as the tile's
run of the example design does. The 17 clocks of I/O are: 1 with `done` high, 1 for the executor
to leave `RUN`, 8 `READ`s, 6 `WRITE`s, 1 with `start` high. The 8 `READ`s and the next 6 `WRITE`s
go back to back, and the last answer is in before the `RUN` is next, so the barrier costs
nothing here. The command FIFO does not hold the host back either: at 1:4 the host's 15 commands
per simulated cycle are queued during the 48 clocks of the run.

## Run it

```bash
../../../tools/setup_tools.sh # once: Yosys, Verilator, UVM into ~/tools
make lint                 # Verilator lint of the RTL
make regress              # UVM: every test against the cluster model, both levels
make regress-regs         # UVM: the register front-end's tests only
make mutants              # planted bugs, one build each: every one must be caught
make perf                 # latency, clocks per simulated cycle and per READ at 4 clock ratios
make perf-regs            # the same work through hostlink_regs, back to back and at 5 clocks per access
make synth                # LUTs, flip-flops, LUTRAM
make fmax                 # clock speed on a Lattice ECP5-85 (place and route), also with hostlink_regs
make depth                # gates on the longest path into every register
make help                 # every target
make AW=12 regress        # the same targets for tiles of 4,096 rows, in build/aw12/
```

`make depth` stays at `AW` 10: `tools/depth.py` takes no macros.

## Limits

- **A `RUN` cannot be cut short from the host.** It ends after N cycles or on `error`. A host
  that sent a large N can only reset the hostlink, and the cluster still ends its current cycle.
- **A host that does not take results holds `READ`s back.** At most 8 results wait in the return
  buffer and 16 in the result FIFO. Then `READ` and `RUN` wait, and the command FIFO fills.
- **This page's tests run against a model of the cluster.** The model follows the
  [cluster side](#cluster-side-cluster-clock) facts: one access per clock, every answer 5 clocks
  later in order, and the row as it is on the clock of `row_re`. The [top-level tests](../../uvm/README.md)
  run the hostlink on the real cluster, with a compiled design compared with its own RTL: 9 of 9
  tests pass on 2 and 3 tiles (2026-12-05).
- **A CPU that blocks on a push can deadlock if it does not read results.** A push waits while the
  command FIFO is full. The FIFO drains only while results find room: `RB_DEPTH` + `DEPTH` = 24
  results can wait unread. A program that has sent 24 `READ`s and `RUN`s whose results it has
  not read must read a result before it sends another, or check `STATUS` bit 1 before each push.
- **`hostlink_regs` is tested with a bus agent in place of the CPU.** The CPU is another component. The
  two together are for the top level.
- **Clock speed is an estimate.** Placed and routed by an open tool, not run on a board. The timing
  constraints for the synchronizers are still not written, so the paths between the two clocks are not checked.

## Decisions

| Decision | Choice | Why |
|---|---|---|
| Handshake | valid/ready | The AXI-Stream rule |
| Clock crossing | Gray pointers through 2 flip-flops | See above |
| FIFO depth | 16, a parameter | Tests reach full and empty quickly |
| `READ`s in flight | One per cluster clock, answers matched by `row_rvalid` and a count | The cluster's row port is a pure pipeline. Waiting for each answer cost 7 clocks per `READ` |
| Where results wait | A return buffer of 8 on the cluster clock, with a slot reserved when a `READ` or `RUN` is issued | An answer cannot be stopped once its `READ` is out, so its place must exist before. The result FIFO's `full` is registered and its read pointer arrives 2 clocks late, and it says nothing about room for answers already in flight. A level signal from the dual-clock FIFO would mean changing it and would still be late and pessimistic. The buffer counts exactly, on one clock, and leaves both FIFOs as they are |
| `RUN` | N cycles from `data[31:0]`, one result for the whole `RUN` | A host runs many simulated cycles with one command: 50 cluster clocks per cycle, 48 of them running (`make perf`) |
| Early stop | After each `done`, a `RUN` stops if `error` is high | Cycles after an error are wasted, and the result's `cycles` says where it rose |
| `RUN` as a barrier | Issued only with no `READ` in flight; nothing issued during a `RUN` | The cluster does not promise a row read across a run. Results stay in order |
| `LOAD` as a barrier | Issued only with no `READ` in flight and no `WRITE` in the last `ROW_LAT` clocks | `LOAD_FF_BASE` changes the row address translation. The tile takes the value in the clock of the access (`tile_state`), so the cluster does not need the wait today. The link does not rely on that. `LOAD` comes once per design, so the wait costs nothing per simulated cycle |
| `head` and `spare` registers | Between the command FIFO and the decision | `cluster_clk` stays above the tile's 165 MHz. Without them: 160 MHz |
| Loading the design | A fourth command, `LOAD` | The host needs no port on the cluster clock |
| Naming a tile | A tile field in every command | A command stands alone. The link keeps no state between commands |
| Reset | One input for both sides | A FIFO with one side reset and the other not is in no defined state |
| The cluster in the testbench | A small model here; the real cluster in the [top-level tests](../../uvm/README.md) on [`system`](../../rtl/README.md) | The link is verified on its own first |
| A read of a tile at or above `TILES` | The cluster answers it with 0 and sets `error` | The hostlink needs no timeout. See the [cluster's errors](../cluster/README.md#errors) |
| Where the CPU's registers live | In `src/components/hostlink/`, as `hostlink_regs` beside `hostlink` | The hostlink owns its command format. The CPU stays a core with a generic bus. The top level only wires the bus to this block |
| Command in four registers, pushed by the store to `CMD3` | `CMD0` to `CMD2` keep their value; the store to `CMD3` carries op, tile and addr and pushes | A `READ`, or a `RUN` with the same N, needs one store; a `WRITE` three. `CMD3` holds `op`, so the store that names the command is the one that sends it |
| A full command FIFO or a missing result | The transfer waits (`bus_ready` low) | Waiting costs the CPU no instructions; a poll loop costs several per turn. `STATUS` is there for a program that must not block |
| `RSP0` does not take, `RSP1` takes | The take is on the high word | A program reads the low word first, then the high word; a `RUN` result needs only `RSP1`. A result is taken exactly once |
| No register between the bus and the FIFOs | `bus_ready`, `cmd_valid`, `rsp_ready` combinational | A transfer that does not wait takes one clock, and a push or take is the same edge as the end of its transfer, so it happens exactly once whatever the waits. A reset finds nothing half done |

## Stages

- [x] 0. Specification
- [x] 1. RTL first pass and a smoke test
- [x] 2. UVM skeleton, one passing test
- [x] 3. Cluster model and scoreboard
- [x] 4. Tests and assertions
- [x] 5. Coverage closure, planted bugs caught
- [x] 6. Measurements written into this page
- [x] 7. The real cluster in place of the model, in the [top-level tests](../../uvm/README.md)
- [x] 8. Register front-end `hostlink_regs`: specification and test plan
- [x] 9. `hostlink_regs` RTL, lint, synthesis, clock speed
- [x] 10. Bus agent, second testbench top, smoke test
- [x] 11. Checks, tests, assertions
- [x] 12. Coverage closure, planted bugs caught
- [x] 13. Measurements written into this page

# hostlink

**Lets a host on its own clock queue work for the [cluster](../cluster/README.md) and collect the results.**

**State: specification. No RTL yet.** What will be tested, and how, is in [uvm/README.md](uvm/README.md).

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
Results come back in the order of their commands.

### Cluster side (cluster clock)

The hostlink drives the [cluster's ports](../cluster/README.md#interface): the load port, the
row port and `start`. It waits for `row_rvalid` after a read and for `done` after a start.

### Reset

One reset input, `rst_n`, active low and asynchronous. The hostlink releases it in step with
each clock, so both sides always leave reset empty. After a reset during traffic the commands
and results that were queued are gone.

## Inside

| Module | Clock | Job |
|---|---|---|
| `hostlink_pkg` | | The command and its fields |
| `hostlink_reset` | Destination | Releases the reset in step with one clock |
| `hostlink_sync` | Destination | Carries one Gray-coded pointer across, through 2 flip-flops |
| `hostlink_fifo` | Both | Dual-clock FIFO, valid/ready on each side, 16 deep (a parameter) |
| `hostlink_exec` | Cluster | Takes one command, drives the cluster, queues the result |
| `hostlink` | Both | The two FIFOs and the executor |

### How a pointer crosses clocks

![A FIFO pointer crossing from one clock to the other](docs/img/crossing.svg)

Only one bit of a Gray-coded pointer changes per step. So a pointer sampled in the middle of a
change is either the old value or the new one, never a value that was not there.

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

## Stages

- [x] 0. Specification
- [ ] 1. RTL first pass and a smoke test
- [ ] 2. UVM skeleton, one passing test
- [ ] 3. Cluster model and scoreboard
- [ ] 4. Tests and assertions
- [ ] 5. Coverage closure, planted bugs caught
- [ ] 6. Measurements written into this page

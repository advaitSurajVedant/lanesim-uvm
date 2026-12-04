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
| `cmd_valid`, `cmd_ready` | in, out | 1, 1 | A command is taken on a clock where both are high |
| `cmd` | in | 77 | The command |
| `rsp_valid`, `rsp_ready` | out, in | 1, 1 | A result is taken on a clock where both are high |
| `rsp` | out | 64 | The result |

The handshake is the valid/ready rule of AXI-Stream, so an AXI port can wrap it later.

### Commands

One command is 77 bits: `{op[1:0], row[10:0], data[63:0]}`. `row` is a row field as the tile defines it.

| `op` | Name | The cluster does | The host gets back |
|---:|---|---|---|
| 0 | `WRITE` | Writes `data` to row `row` | Nothing |
| 1 | `RUN` | Runs one simulated cycle | The error flag and the clock count |
| 2 | `READ` | Reads row `row` | The 64-bit row |

### Cluster side (cluster clock)

The hostlink drives the same ports a host drives today: write a row, read a row, `start`, and it
waits for `done`.

## Inside

| Module | Clock | Job |
|---|---|---|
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
| The cluster in the testbench | A small model first, then the real tile | The link is verified on its own first |

## Open questions

| Question | Why it is open |
|---|---|
| How is the program loaded? | The three commands only reach rows. Program memory has its own write port |
| How does a command name a tile? | The command format has no tile field. With one tile it needs none |

## Stages

- [x] 0. Specification
- [ ] 1. RTL first pass and a smoke test
- [ ] 2. UVM skeleton, one passing test
- [ ] 3. Cluster model and scoreboard
- [ ] 4. Tests and assertions
- [ ] 5. Coverage closure, planted bugs caught
- [ ] 6. Measurements written into this page

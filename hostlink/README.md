# hostlink: a host on another clock feeds the tile

**Status: spec. No RTL yet.** This page is the plan the code is built from.

## The problem

```mermaid
pie showData title Clocks per simulated cycle on tile v1 (accumulator, 66 total)
  "Running the design" : 42
  "Host writing inputs and reading outputs" : 24
```

- **36% of every cycle is host I/O.** The tile waits while the host talks to it.
- **The host must share the tile's clock.** A real host (Ethernet, USB, a soft CPU) does not.

## The fix

The host queues commands in a FIFO and collects results from another. Each side keeps its own clock.

```mermaid
flowchart LR
  subgraph hc["host clock"]
    H["host"]
  end
  subgraph link["hostlink"]
    CF["command FIFO<br/>16 deep"]
    EX["command<br/>executor"]
    RF["result FIFO<br/>16 deep"]
  end
  subgraph tc["tile clock"]
    T["tile"]
  end
  H -- "cmd<br/>valid / ready" --> CF --> EX -- "write · run · read" --> T
  T -- "done, row data" --> EX --> RF -- "rsp<br/>valid / ready" --> H
```

## Commands

One command is 77 bits: `{op[1:0], row[10:0], data[63:0]}`.

| `op` | Name | The tile does | The host gets back |
|---|---|---|---|
| 0 | `WRITE` | Writes `data` to row `row` | nothing |
| 1 | `RUN` | Runs one simulated cycle | error flag and clock count |
| 2 | `READ` | Reads row `row` | the 64-bit row |

## How data crosses clocks safely

```mermaid
flowchart LR
  W["write pointer<br/>(binary)"] --> G["to Gray code<br/>1 bit changes per step"] --> S["2 flip-flops<br/>in the other clock"] --> C["compare with<br/>read pointer"] --> F["empty / full"]
```

A pointer sampled in the middle of a change is still a valid value, because only one bit moves.

## Modules

| Module | Clock | Job |
|---|---|---|
| `sync_2ff` | destination | Carries one Gray-coded pointer across |
| `async_fifo` | both | Dual-clock FIFO with valid/ready on each side |
| `cmd_executor` | tile | Pops a command, drives the tile, pushes the result |
| `hostlink` | both | Top level: two FIFOs and the executor |

## How it will be verified

```mermaid
flowchart LR
  seq["sequences"] --> ca["command agent<br/>host clock"] --> dut["hostlink"]
  dut --> ra["result agent<br/>host clock"]
  dut <--> tm["tile model<br/>tile clock"]
  ca --> sb["scoreboard"]
  ra --> sb
  tm --> sb
```

| What must hold | Test | Checked by |
|---|---|---|
| No word lost, repeated or reordered | Random traffic; fill levels empty, 1, half, full | Scoreboard |
| Works at any clock ratio | Sweep host:tile from 1:4 to 4:1 | Scoreboard |
| Backpressure | Host stalls; tile busy | Assertions: no write when full, no read when empty |
| Gray pointers | Every test | Assertion: at most 1 bit changes per step |
| Reset | Reset either side mid-traffic | Scoreboard, assertions |
| The tests can fail | Planted bugs: binary pointers, full flag off by one | Tests must fail |

## What will be measured

| Number | Compared with |
|---|---|
| Clocks per simulated cycle | 24 host clocks today |
| Latency, command in to result out | per clock ratio |
| FPGA resources | Yosys `synth_xilinx` |

## Decisions

| Decision | Choice | Why |
|---|---|---|
| Handshake | valid/ready | Same rule as AXI-Stream, so the AXI port can wrap it later |
| Clock crossing | Gray pointers through 2 flip-flops | See above |
| FIFO depth | 16, a parameter | Tests reach full and empty quickly |
| `RUN` | One simulated cycle per command | Smallest state machine |
| Tile in the testbench | A small model first, then the real v1 tile | The link is verified on its own first |

## Stages

- [x] 0. Spec
- [ ] 1. RTL first pass and smoke test
- [ ] 2. UVM skeleton, one passing test
- [ ] 3. Tile model and scoreboard
- [ ] 4. Tests and assertions
- [ ] 5. Coverage closure, planted bugs caught
- [ ] 6. Measurements written into this page
- [ ] 7. Review pass

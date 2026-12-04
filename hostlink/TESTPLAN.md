# hostlink test plan

All testing is UVM. Nothing is implemented yet, so every status is "planned".

## How correctness is decided

```mermaid
flowchart LR
  seq["sequences"] --> ca["command agent<br/>host clock"] --> dut["hostlink"]
  dut --> ra["result agent<br/>host clock"]
  dut <--> tm["tile model<br/>tile clock"]
  ca --> sb["scoreboard"]
  ra --> sb
  tm --> sb
```

The scoreboard sees every command that goes in. It predicts what the tile model must receive and
which results must come back, in order. In the last stage the tile model is swapped for the real
v1 tile, and the results are compared with the same tile driven directly.

## Requirements

| # | The link must | Test | Coverage | Checked by | Status |
|---|---|---|---|---|---|
| H1 | Lose, repeat or reorder no word | Random traffic on both FIFOs | Fill level: empty, 1, half, full-1, full | Scoreboard | Planned |
| H2 | Work at any clock ratio | Sweep host:tile from 1:4 to 4:1, unrelated phases | Clock ratio bins | Scoreboard | Planned |
| H3 | Apply backpressure correctly | Host stalls `rsp_ready`; tile busy on long runs | Full reached on each FIFO; stall lengths | Assertions: no write when full, no read when empty | Planned |
| H4 | Cross clocks with Gray pointers | Every test | n/a | Assertion: a synchronized pointer changes at most 1 bit per step | Planned |
| H5 | Survive a reset on either side mid-traffic | Reset one side, then the other | Reset while non-empty | Scoreboard flush, assertions | Planned |
| H6 | Execute `WRITE`, `RUN`, `READ` | Each op, back to back, mixed | Op x previous op | Tile model compare | Planned |

## Do the tests fail when they should?

| Planted problem | Expected | Status |
|---|---|---|
| Binary pointers in place of Gray | Pointer assertion fires | Planned |
| Full flag off by one | A word is overwritten; scoreboard mismatch | Planned |

## Measurements

| Number | Source | Compared with |
|---|---|---|
| Clocks per simulated cycle | Counted by the UVM driver | 24 host clocks today |
| Latency, command in to result out | Monitor timestamps, per clock ratio | |
| FPGA resources | Yosys `synth_xilinx` | |

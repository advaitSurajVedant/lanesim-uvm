# hostlink test plan

**What the hostlink must do, which test will show it, and what will decide pass or fail.**
All testing will be UVM. Nothing is built yet, so every row is planned. The specification is
[../README.md](../README.md).

## How correctness will be decided

| Component | Clock | Job |
|---|---|---|
| Command agent | Host | Drives `cmd`. Reports every command taken |
| Result agent | Host | Drives `rsp_ready`. Reports every result |
| Cluster model | Cluster | Stands in for the cluster: stores rows, takes `start`, answers `done` |
| Scoreboard | | From the commands, predicts what the cluster model must see and which results must come back, in order |

In the last stage the cluster model is swapped for the real cluster, and the results are
compared with the same cluster driven directly.

## Requirements

| # | The link must | Test | Coverage | Checked by |
|---|---|---|---|---|
| H1 | Lose, repeat or reorder no word | Random traffic on both FIFOs | Fill level: empty, 1, half, full - 1, full | Scoreboard |
| H2 | Work at any clock ratio | Host to cluster from 1:4 to 4:1, unrelated phases | Clock ratio bins | Scoreboard |
| H3 | Apply backpressure | The host stalls `rsp_ready`; the cluster is busy on long runs | Full reached on each FIFO; stall lengths | Assertions: no write when full, no read when empty |
| H4 | Cross clocks with Gray pointers | Every test | | Assertion: a synchronized pointer changes at most 1 bit per step |
| H5 | Come out of a reset during traffic empty and working | Reset while commands and results are queued | Reset while not empty, on each FIFO | Scoreboard flush, assertions |
| H6 | Execute `WRITE`, `RUN`, `READ` and `LOAD` for the named tile | Each command, back to back, mixed | Command x previous command; tile; load kind | Cluster model compare |
| H7 | Return results in the order of their commands | Mixed `RUN` and `READ` with a slow host | | Scoreboard |

## Do the tests fail when they should?

| Planted problem | Expected |
|---|---|
| Binary pointers in place of Gray | The pointer assertion fires |
| Full flag off by one | A word is overwritten; scoreboard mismatch |

## Measurements

| Number | Source | Compared with |
|---|---|---|
| Clocks per simulated cycle | Counted by the UVM driver | 24 host clocks today |
| Latency, command in to result out | Monitor timestamps, per clock ratio | |
| FPGA resources | `tools/synth.sh` | |

## Status

| Date | Result |
|---|---|
| 2026-12-04 | Planned. No testbench yet |

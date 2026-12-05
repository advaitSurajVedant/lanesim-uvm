# hostlink test plan

**What the hostlink must do, which test shows it, and what decides pass or fail.** All testing is
UVM. The specification is [../README.md](../README.md).

## How correctness is decided

| Level | What runs | The hostlink's answer is compared with | Why that is trusted |
|---|---|---|---|
| Link (`hostlink/`) | Directed and random commands, two clocks at any ratio, host stalls, resets | A prediction from the commands alone: every action on the cluster's ports and every result, in order | The prediction and the cluster model are written from the two specifications and know nothing about the FIFOs or the executor |
| Real cluster | The same tests with the cluster's RTL in place of the model, compared with the cluster driven directly | The cluster driven directly | Planned |

![The UVM environment](../docs/img/tb.svg)

| Component | Clock | Job |
|---|---|---|
| Command agent | Host | Drives `cmd_valid` and `cmd`, holds them until `cmd_ready`. Reports every command taken |
| Result agent | Host | Drives `rsp_ready`, with stalls by knob. Reports every result taken |
| Cluster model | Cluster | Stands in for the cluster: stores rows per tile and load words, answers `row_re` `HOST_RD_LAT` = 5 clocks later (from `cluster_pkg`), with 0 for a tile at or above `TILES`, `start` then `busy` for a random number of clocks then `done`, `error`, `cycles` |
| Scoreboard | | From the commands, predicts every port action the cluster model must see and every result that must come back, in order |

The scoreboard checks three things:

1. **Command path.** Each command taken queues the port action it must cause. Each action the
   cluster monitor sees must be the next one, field by field.
2. **Result path.** Each action seen is applied to a reference of the cluster (rows, load words,
   `error`, `cycles`). A `READ` or a `RUN` queues the result it must give. Each result the host
   takes must be the next one.
3. **At the end.** Anything still queued is lost. The reference's rows and load words must equal
   the cluster model's: the cluster model compare.

A reset flushes both queues, since the specification says queued words are gone, and restarts
`error` and `cycles` of the reference. So no word may be lost, repeated or reordered, before or
after a reset.

## Requirements

| # | The link must | Test | Coverage | Checked by |
|---|---|---|---|---|
| H1 | Lose, repeat or reorder no word | `hostlink_traffic_test`: random commands, gaps, host stalls up to 120 clocks, runs of 1 to 120 clocks | Fill level of each FIFO: empty, 1, half, full - 1, full (100% in this test) | Scoreboard, both paths |
| H2 | Work at any clock ratio | `hostlink_ratio_test`: f_host : f_cluster of 1:4, 1:2, 1:1, 2:1, 4:1, and 10 ns : 13.7 ns, 13.1 ns : 7.3 ns. `+HOST_NS`, `+CLUSTER_NS`, `+PHASE_NS` for any other | Clock ratio, 6 bins | Scoreboard |
| H3 | Apply backpressure | `hostlink_backpressure_test`: the host takes nothing for 400 clocks; long host stalls on mostly `READ`s; runs of 100 to 250 clocks | Full on each FIFO; stall lengths 1, 2-7, 8-31, 32+ for the host on results and for the link on commands | `a_no_write_when_full`, `a_no_read_when_empty`, `a_w_stable`, `a_r_stable`, scoreboard |
| H4 | Cross clocks with Gray pointers | Every test | | `a_wptr_one_bit`, `a_rptr_one_bit` |
| H5 | Come out of a reset during traffic empty and working | `hostlink_reset_test`: 8 resets, each while both FIFOs hold 2 or more words; 14 tiles, so `error` is set and must clear | Reset while not empty, on each FIFO | Scoreboard flush, then exact traffic; assertions |
| H6 | Execute `WRITE`, `RUN`, `READ` and `LOAD` for the named tile | `hostlink_cmds_test`: each command after each command, back to back; every tile; every load kind; then random with no gaps | Command x previous command (16 bins); tile (16); load kind (4) | Scoreboard, cluster model compare, `a_idle_cluster_only`, `a_one_action` |
| H7 | Return results in the order of their commands | `hostlink_order_test`: `RUN` and `READ` mixed, runs of 1 to 60 clocks, the host stalls half the time | | Scoreboard |
| H8 | Reach 100% of the coverage model | `hostlink_closure_test`: every sequence above in one simulation | All 7 covergroups | The test fails below 100% |

## Do the tests fail when they should?

`BUG` is a 5-bit parameter of `hostlink`, one bit per planted bug (`BUG_*` in
`rtl/hostlink_pkg.sv`). The default, 0, is the hostlink as specified. `make mutants` builds each
one and runs `hostlink_traffic_test` and `hostlink_backpressure_test` on it. Both must catch it.

| `BUG` | Planted problem | Expected | Result, 2026-12-04, seed 1 |
|---|---|---|---|
| `00001` | Binary pointers in place of Gray | The pointer assertions fire. No mismatch: a simulation has no metastability, so every word still arrives | Caught by both: 0 mismatches, 1,492 and 1,528 assertion errors |
| `00010` | Full flag one word late | A word is overwritten; scoreboard mismatch | Caught by both: 388 and 459 mismatches |
| `00100` | Empty flag one word early | The last word waits for the next one; at the end it is lost | Caught by both: 2 words lost in each, after the watchdog ended the test |
| `01000` | The executor does not wait for `done` | A `RUN` returns the old `cycles`; scoreboard mismatch | Caught by both: 135 and 104 `RUN` results wrong |
| `10000` | A result that finds the result FIFO full is dropped | Scoreboard mismatch | Caught by both: 177 and 32 mismatches |

## Coverage model (`hostlink/env/hostlink_coverage.sv`)

Sampled from what the monitors saw. The fill levels come from two probes, the words in each
FIFO worked out from its two binary pointers; no check reads them.

| Covergroup | Sampled | Bins |
|---|---|---|
| `cg_fill` | Every host clock | Words in each FIFO: 0, 1, 8, 15, 16 |
| `cg_ratio` | Every command | f_host : f_cluster: 1:4, 1:2, 1:1, 2:1, 4:1, unrelated |
| `cg_cmd` | Every command | Command x previous command, 4 x 4 |
| `cg_tile` | Every `WRITE`, `READ`, `LOAD` | Tile 0 to 15 |
| `cg_kind` | Every `LOAD` | `LOAD_PROG`, `LOAD_FF_BASE`, `LOAD_XCHG`, `LOAD_XCHG_LEN` |
| `cg_stall` | Every stall | Host on results and link on commands: 1, 2-7, 8-31, 32+ clocks |
| `cg_reset` | Every reset | Command FIFO not empty; result FIFO not empty |

Single tests stay below 100% by design: only `hostlink_ratio_test` changes the clocks and only
`hostlink_reset_test` resets. `hostlink_closure_test` must reach 100% of all seven.

## Assertions (`sva/hostlink_sva.sv`)

Bound into every `hostlink_fifo` and into `hostlink_exec`. A failure is a `uvm_error` with id
`HOSTLINK_SVA`, so it counts in the summary and the run goes on.

| Assertion | Where | Checks |
|---|---|---|
| `a_no_write_when_full` | Each FIFO, write clock | A word is written only while fewer than 16 are held |
| `a_no_read_when_empty` | Each FIFO, read clock | A word is read only while one is held |
| `a_wptr_one_bit`, `a_rptr_one_bit` | Each FIFO, the pointer's own clock | The pointer that crosses changes at most 1 bit per clock |
| `a_w_stable`, `a_r_stable` | Each FIFO, both sides | A word offered and not taken stays offered and unchanged |
| `a_idle_cluster_only` | Executor | Load, write, read or start only while `busy` is low |
| `a_one_action` | Executor | At most one of `load_we`, `row_we`, `row_re`, `start` per clock |

The cluster model reports a check failure if it is touched or started while busy. The cluster
monitor checks the model's own timing: `row_rvalid` exactly `HOST_RD_LAT` = 5 clocks after `row_re`.

## Measurements

| Number | Run | Source | Result, 2026-12-05 |
|---|---|---|---|
| `READ` latency, command taken to result taken, host idle | `make perf` | Monitor timestamps in the scoreboard | 14 host clocks at 1:1; 6 at 1:4; 43 to 45 at 4:1; 16 to 17 at 10 ns : 13.7 ns |
| Cluster clocks per simulated cycle: 6 writes, `RUN`, 8 reads, runs of 48 clocks | `make perf` | The cluster model counts clocks between starts | 113: 48 busy, 65 for the I/O. With the host on the tile's ports: 74, of them 26 for the I/O |
| Host clocks per simulated cycle, same work | `make perf` | Time from the first command to the last result | 113.1 at 1:1; 28.4 at 1:4; 452.2 at 4:1; 154.9 at 10 ns : 13.7 ns |
| LUTs, flip-flops, LUTRAM | `make synth` | Yosys | 175 LUTs, 247 flip-flops, 27 `RAM32M` |
| Gates on the longest path | `make depth` | Yosys netlist | 13 |

## Run it

```bash
make regress                                   # every test, about 5 s after the build
make sim TEST=hostlink_ratio_test SEED=7       # one of them
make mutants                                   # 5 planted bugs, one build each
make perf                                      # the measurements
./build/uvm/Vtb_hostlink_top +UVM_TESTNAME=hostlink_traffic_test +HOST_NS=10 +CLUSTER_NS=13.7 +PHASE_NS=2.9
```

Logs go to `build/logs/`. One build takes about 2 minutes with `JOBS=2`.

| Knob | Default | Effect |
|---|---:|---|
| `+CMDS=n` | 1,000 | Commands per random phase |
| `+HOST_NS`, `+CLUSTER_NS`, `+PHASE_NS` | 10, 10, 0 | Clock periods and the cluster clock's start, ns |
| `+RUN_MIN`, `+RUN_MAX` | 1, 20 | Clocks `busy` stays high per run (most tests set their own) |
| `+STALL=p`, `+STALL_MAX=n` | 0, 8 | % chance per host clock that the host stops taking results, and the longest stop |
| `+TILES=n` | 16 | Tiles in the cluster model |
| `+WATCHDOG_US=n` | 100 | A test that moves nothing for this long reports the link stuck and ends |
| `SEED=n` | 1 | Every random choice |

`tools/regress.py` reads two of its columns its own way here. `cycles` is the number of `RUN`
results checked. `lanes ok` counts the two paths with no mismatch: commands to the cluster,
results to the host.

## Status

| Date | Code | Result |
|---|---|---|
| 2026-12-04 | First RTL and testbench, against the cluster model | 8 of 8 tests passed (`make regress`, seeds 1 and 2), 0 mismatches, 0 assertion errors. `hostlink_closure_test` reached 100% coverage. 5 of 5 planted bugs caught by both tests (`make mutants`). `make lint` clean. Measurements as above |
| 2026-12-05 | Cluster model with the cluster's 5-clock row read | 8 of 8 tests passed (`make regress`, seed 1), 0 mismatches, 0 assertion errors, `hostlink_closure_test` at 100%. 5 of 5 planted bugs caught by both tests (`make mutants`). `make lint` clean. Measurements as above |

Not run: the real cluster in place of the model, timing of the synchronizers (not
placed and routed).

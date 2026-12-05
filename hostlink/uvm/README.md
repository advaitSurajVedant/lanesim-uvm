# hostlink test plan

**What the hostlink must do, which test shows it, and what decides pass or fail.** All testing is
UVM. The specification is [../README.md](../README.md).

## How correctness is decided

| Level | What runs | The hostlink's answer is compared with | Why that is trusted |
|---|---|---|---|
| Link (`hostlink/`) | Directed and random commands, two clocks at any ratio, host stalls, resets | A prediction from the commands alone: every action on the cluster's ports and every result, in order | The prediction and the cluster model are written from the two specifications and know nothing about the FIFOs or the executor |
| Real cluster | A compiled design run through the hostlink on the cluster's RTL, in the [top-level tests](../../uvm/README.md) | The design's own RTL, 64 lanes, and a prediction of every result | Done at the top level, 2026-12-05 |

![The UVM environment](../docs/img/tb.svg)

| Component | Clock | Job |
|---|---|---|
| Command agent | Host | Drives `cmd_valid` and `cmd`, holds them until `cmd_ready`. Reports every command taken |
| Result agent | Host | Drives `rsp_ready`, with stalls by knob. Reports every result taken |
| Cluster model | Cluster | Stands in for the cluster: stores rows per tile and load words, takes one access per clock, answers every `row_re` `HOST_RD_LAT` = 5 clocks later in order (from `cluster_pkg`), with 0 for a tile at or above `TILES`. `start`, then `busy` from the next clock for a random number of clocks, then `done`, `error`, `cycles`. Knobs: `err_cycles` makes `error` go high at the end of a chosen run; `cluster_reset` = 0 keeps the cluster running over the hostlink's reset (its own reset). A `READ` still in flight when `start` comes is answered with its row inverted: the cluster does not promise a read across a run |
| Scoreboard | | From the commands, predicts every port action the cluster model must see and every result that must come back, in order |

The scoreboard checks three things:

1. **Command path.** Each command taken queues the port action it must cause; a `RUN` of N
   queues N starts. Each action the cluster monitor sees must be the next one, field by field.
2. **Result path.** Each action seen is applied to a reference of the cluster (rows, load words,
   `error`, `cycles`). A `READ` queues its row, in command order, so a `READ` right behind a
   `WRITE` of the same row expects the new value. A `RUN` ends at its N-th start, or at a start
   after which the reference's `error` is high, and then queues `{31'b0, error, cycles}`. A
   `RUN` of N = 0 queues that result when it reaches the head. Each result the host takes must be
   the next one.
3. **At the end.** Anything still queued is lost. The reference's rows and load words must equal
   the cluster model's: the cluster model compare.

A reset flushes both queues, since the specification says queued words are gone, and restarts
`error` and `cycles` of the reference if the reset reaches the cluster model. So no word may be
lost, repeated or reordered, before or after a reset. An answer to a `READ` from before a reset
that the link took would show as an extra result.

## Requirements

| # | The link must | Test | Coverage | Checked by |
|---|---|---|---|---|
| H1 | Lose, repeat or reorder no word | `hostlink_traffic_test`: random commands, gaps, host stalls up to 120 clocks, runs of 1 to 120 clocks, `RUN` of N = 0 to 20, `error` high from simulated cycle 150 | Fill level of each FIFO: empty, 1, half, full - 1, full (100% in this test) | Scoreboard, both paths |
| H2 | Work at any clock ratio | `hostlink_ratio_test`: f_host : f_cluster of 1:4, 1:2, 1:1, 2:1, 4:1, and 10 ns : 13.7 ns, 13.1 ns : 7.3 ns. `+HOST_NS`, `+CLUSTER_NS`, `+PHASE_NS` for any other | Clock ratio, 6 bins | Scoreboard |
| H3 | Apply backpressure; issue no `READ` without a slot | `hostlink_backpressure_test`: the host takes nothing for 400 clocks while `READ`s keep coming, so the result FIFO and then the return buffer fill; long host stalls on mostly `READ`s; runs of 100 to 250 clocks | Full on each FIFO; return buffer level 0, 1, half, full; stall lengths 1, 2-7, 8-31, 32+ for the host on results and for the link on commands | `a_slots`, `a_rb_no_write_full`, `a_rb_no_read_empty`, `a_rb_room`, `a_no_write_when_full`, `a_no_read_when_empty`, `a_w_stable`, `a_r_stable`, scoreboard (every result in order afterwards) |
| H4 | Cross clocks with Gray pointers | Every test | | `a_wptr_one_bit`, `a_rptr_one_bit` |
| H5 | Come out of a reset during traffic empty and working | `hostlink_reset_test`: 8 resets while both FIFOs hold 2 or more words (14 tiles, so `error` is set and must clear); 4 resets during a `RUN` of 30 with the cluster on its own reset; 6 short pulses (half a cluster clock) with `READ`s in flight, so their answers arrive after the release; 3 resets with 2 to 6 results in the return buffer. Exact traffic after each | Reset while not empty, on each FIFO | Scoreboard flush, then exact traffic; `a_boot`; the late answers count (27 at seed 1) with no extra result |
| H6 | Execute `WRITE`, `RUN`, `READ` and `LOAD` for the named tile | `hostlink_cmds_test`: each command after each command, back to back; every tile; every load kind; then random with no gaps | Command x previous command (16 bins); tile (16); load kind (4) | Scoreboard, cluster model compare, `a_idle_cluster_only`, `a_one_action` |
| H7 | Return results in the order of their commands | `hostlink_order_test`: on every tile a `READ` before, between and after `WRITE`s of the same row, no gaps; `READ`s, `RUN`, `READ`s, 20 times; `WRITE`, `READ`, `RUN`, `LOAD` mixed with no gaps and the host stalling half the time; `RUN` and `READ` mixed with runs of 1 to 60 clocks | | Scoreboard |
| H8 | Reach 100% of the coverage model | `hostlink_closure_test`: every sequence above in one simulation | All 12 covergroups | The test fails below 100% |
| H9 | Issue one `READ` per cluster clock when nothing blocks | `hostlink_burst_test`: bursts of 1 to 40 `READ`s back to back with the host taking at once, then the same with host stalls up to 40 clocks | `READ`s in flight: 1, 2, 3-5, 6+ | `a_read_rate`; the sequence fails a burst of n that takes more than n cluster clocks from first to last `row_re` (40 of 40 passed); scoreboard |
| H10 | Run a `RUN` of N cycles, stop it on `error`, keep it behind `READ`s | `hostlink_run_test`: N = 0, 1, 2, 3, 9, 10, 57, 200; `error` high in the first, a middle and the last cycle (N = 1, 5, 40); `RUN` right behind 1 to 6 `READ`s and right behind a `WRITE`; `error` high before the `RUN` (N = 0, 3, 5, 9, 13) | `RUN` count 0, 1, 2-9, 10+; ended by count, by `error`; `RUN` waited for a `READ` in flight | Scoreboard (starts and results), `a_run_starts`, `a_no_start_reading`, `a_idle_cluster_only` |
| H11 | Hold `LOAD` until the row port is quiet | `hostlink_load_test`: `LOAD` right behind 1 to 6 `READ`s; right behind a `WRITE` and behind 1 to 6 `WRITE`s in a row; `WRITE` and `READ` right behind a `LOAD` | `LOAD` waited for a `READ` in flight; `LOAD` waited for the window after a `WRITE` | `a_load_quiet`, scoreboard |

## Do the tests fail when they should?

`BUG` is a 9-bit parameter of `hostlink`, one bit per planted bug (`BUG_*` in
`rtl/hostlink_pkg.sv`). The default, 0, is the hostlink as specified. `make mutants` builds each
one and runs `hostlink_traffic_test` and `hostlink_backpressure_test` on it. Both must catch it.

| `BUG` | Planted problem | Expected | Result, 2026-12-05, seed 1: traffic, backpressure |
|---|---|---|---|
| `000000001` | Binary pointers in place of Gray | The pointer assertions fire. No mismatch: a simulation has no metastability, so every word still arrives | Caught by both: 0 mismatches; 1,510 and 1,530 assertion errors (`a_wptr_one_bit`, `a_rptr_one_bit`) |
| `000000010` | Full flag one word late | A word is overwritten; scoreboard mismatch | Caught by both: 1,516 and 1,482 mismatches; 521 and 780 assertion errors (`a_no_write_when_full`, `a_r_stable`) |
| `000000100` | Empty flag one word early | The last word waits for the next one; at the end it is lost | Caught by both: 2 words lost in each (a command and a result), after the watchdog ended the test |
| `000001000` | The executor does not wait for the last `done` of a `RUN` | A `RUN` returns the old `cycles`; scoreboard mismatch | Caught by both: 112 and 63 `RUN` results wrong |
| `000010000` | The return buffer hands a result to a full result FIFO | The result is lost; scoreboard mismatch | Caught by both: 247 and 32 mismatches (wrong and lost results); 26 and 41 assertion errors (`a_rb_room`, `a_w_stable`) |
| `000100000` | A `READ` is issued without a reserved slot | The return buffer overflows when the host stalls: a result is overwritten or lost | Caught by both: 1 and 20 mismatches; 67 and 16 assertion errors (`a_slots`, `a_rb_no_write_full`) |
| `001000000` | `start` of a `RUN` while a `READ` is in flight | The cluster model answers that `READ` with its row inverted, and the `RUN`'s result can pass it | Caught by both: 177 and 19 mismatches; 73 and 6 assertion errors (`a_no_start_reading`) |
| `010000000` | A `RUN` of N >= 1 runs N + 1 cycles | An extra start; every action after it is out of step | Caught by both: 1,543 and 1,523 mismatches; 38 and 19 assertion errors (`a_run_starts`) |
| `100000000` | A `RUN` does not stop when `error` is high | After `error` rises (cycle 150 and cycle 60), a `RUN` of N >= 2 runs N cycles | Caught by both: 1,113 and 1,292 mismatches; 0 assertion errors (no assertion checks the early stop; the scoreboard does) |

## Coverage model (`hostlink/env/hostlink_coverage.sv`)

Sampled from what the monitors saw. Some come from probes into the hostlink: the words in each
FIFO from its two binary pointers, the results in the return buffer, and the waits of the
command in the executor's `head`. No check reads a probe.

| Covergroup | Sampled | Bins |
|---|---|---|
| `cg_fill` | Every host clock | Words in each FIFO: 0, 1, 8, 15, 16 |
| `cg_ratio` | Every command | f_host : f_cluster: 1:4, 1:2, 1:1, 2:1, 4:1, unrelated |
| `cg_cmd` | Every command | Command x previous command, 4 x 4 |
| `cg_tile` | Every `WRITE`, `READ`, `LOAD` | Tile 0 to 15 |
| `cg_kind` | Every `LOAD` | `LOAD_PROG`, `LOAD_FF_BASE`, `LOAD_XCHG`, `LOAD_XCHG_LEN` |
| `cg_stall` | Every stall | Host on results and link on commands: 1, 2-7, 8-31, 32+ clocks |
| `cg_reset` | Every reset | Command FIFO not empty; result FIFO not empty |
| `cg_inflight` | Every `row_re` | `READ`s in flight, this one included, counted as the executor counts them: 1, 2, 3-5, 6+ |
| `cg_rb` | Every change of the return buffer's level | Results in it: 0, 1, 4 (half), 8 (full) |
| `cg_run_n` | Every `RUN` taken | N: 0, 1, 2-9, 10+ |
| `cg_run_end` | Every `RUN` that started and ended | By count (its N-th `done`), by `error` (a `done` with `error` high before the N-th) |
| `cg_wait` | Every wait that starts | A `RUN` in the executor's `head` waits for a `READ` in flight; a `LOAD` waits for a `READ` in flight; a `LOAD` waits for the window after a `WRITE` |

Single tests stay below 100% by design: only `hostlink_ratio_test` changes the clocks, and only
`hostlink_reset_test` resets with words queued. `hostlink_closure_test` must reach 100% of all twelve.

## Assertions (`sva/hostlink_sva.sv`)

Bound into every `hostlink_fifo`, into `hostlink_exec` and into `hostlink_rbuf`. A failure is a
`uvm_error` with id `HOSTLINK_SVA`, so it counts in the summary and the run goes on.

| Assertion | Where | Checks |
|---|---|---|
| `a_no_write_when_full` | Each FIFO, write clock | A word is written only while fewer than 16 are held |
| `a_no_read_when_empty` | Each FIFO, read clock | A word is read only while one is held |
| `a_wptr_one_bit`, `a_rptr_one_bit` | Each FIFO, the pointer's own clock | The pointer that crosses changes at most 1 bit per clock |
| `a_w_stable`, `a_r_stable` | Each FIFO, both sides | A word offered and not taken stays offered and unchanged |
| `a_idle_cluster_only` | Executor | Load, write, read or start only while `busy` is low |
| `a_one_action` | Executor | At most one of `load_we`, `row_we`, `row_re`, `start` per clock |
| `a_no_start_reading` | Executor | No `start` while a `READ` is in flight |
| `a_slots` | Executor | Reserved slots never above `RB_DEPTH` = 8 |
| `a_load_quiet` | Executor | No `load_we` within `ROW_LAT` = 5 clocks after a `row_we` or `row_re` |
| `a_boot` | Executor | Nothing driven in the first `ROW_LAT` + 1 = 6 clocks after reset |
| `a_run_starts` | Executor | A `RUN` of N causes at most N starts |
| `a_read_rate` | Executor | A `READ` in `head`, `busy` low, no `RUN` in progress, a free slot, the 6 clocks after reset over: `row_re` on the next clock |
| `a_rb_no_write_full` | Return buffer | Written only while it holds fewer than 8 results |
| `a_rb_no_read_empty` | Return buffer | A result leaves only while one is held |
| `a_rb_room` | Return buffer | A result leaves only into a result FIFO with room |

The cluster model reports a check failure if it is touched or started while busy. The cluster
monitor checks the model's own timing: `row_rvalid` exactly `HOST_RD_LAT` = 5 clocks after `row_re`.

## Measurements

Before is the hostlink that handled one command at a time (commit `3d76490`), measured again on
2026-12-05 with the same `make perf`.

| Number | Run | Source | Before | After, 2026-12-05 |
|---|---|---|---|---|
| `READ` latency, command taken to result taken, host idle, host clocks | `make perf` | Monitor timestamps in the scoreboard | 14 at 1:1; 6 at 1:4; 43 to 45 at 4:1; 16 to 17 at 10 ns : 13.7 ns | 16 at 1:1; 6 at 1:4; 51 to 61 at 4:1; 19 to 20 at 10 ns : 13.7 ns |
| Cluster clocks per simulated cycle: 6 writes, `RUN` of 1, 8 reads, runs of 48 clocks | `make perf` | The cluster model counts clocks between starts | 113 at each ratio: 48 busy, 65 for the I/O | 65 at each ratio: 48 busy, 17 for the I/O. With the host on the tile's ports: 74, of them 26 for the I/O |
| Host clocks per simulated cycle, same work | `make perf` | Time from the first command to the last result | 113.1 at 1:1; 28.4 at 1:4; 452.2 at 4:1; 154.9 at 10 ns : 13.7 ns | 65.2 at 1:1; 16.4 at 1:4; 260.5 at 4:1; 89.2 at 10 ns : 13.7 ns |
| Cluster clocks per `READ`, a burst of 100 | `make perf` | The cluster model counts clocks from the first `row_re` to the last | not measured (7 by design) | 1.00 at 1:1, 4:1, 10 ns : 13.7 ns; 4.00 at 1:4 (one command per host clock) |
| Cluster clocks per simulated cycle in one `RUN` of 100, runs of 48 clocks | `make perf` | The cluster model counts clocks between starts | no such `RUN` | 50.0 at each ratio: 48 busy, 2 between runs |
| LUTs, flip-flops, LUTRAM | `make synth` | Yosys | 175 LUTs, 247 flip-flops, 27 `RAM32M` | 318 LUTs, 428 flip-flops, 38 `RAM32M` |
| Gates on the longest path | `make depth` | Yosys netlist | 13 | 18 |

## Run it

```bash
make regress                                   # every test, about 8 s after the build
make sim TEST=hostlink_ratio_test SEED=7       # one of them
make mutants                                   # 9 planted bugs, one build each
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
results checked (one per `RUN`, whatever its N). `lanes ok` counts the two paths with no
mismatch: commands to the cluster, results to the host.

## Status

| Date | Code | Result |
|---|---|---|
| 2026-12-04 | First RTL and testbench, against the cluster model | 8 of 8 tests passed (`make regress`, seeds 1 and 2), 0 mismatches, 0 assertion errors. `hostlink_closure_test` reached 100% coverage. 5 of 5 planted bugs caught by both tests (`make mutants`). `make lint` clean. Measurements: in this page's git history |
| 2026-12-05 | Cluster model with the cluster's 5-clock row read | 8 of 8 tests passed (`make regress`, seed 1), 0 mismatches, 0 assertion errors, `hostlink_closure_test` at 100%. 5 of 5 planted bugs caught by both tests (`make mutants`). `make lint` clean. Measurements: the Before column above |
| 2026-12-05 | `READ`s in flight, return buffer, `RUN` with a count, `LOAD` and `RUN` as barriers, `head` and `spare` registers | 11 of 11 tests passed (`make regress`, seed 1, clean build; also seeds 2 and 3), 0 mismatches, 0 assertion errors, `hostlink_closure_test` at 100% of 12 covergroups. 9 of 9 planted bugs caught by both tests (`make mutants`). `make lint` clean. Measurements: the After column above |

The real cluster in place of the model runs in the [top-level tests](../../uvm/README.md). It
found one gap in this testbench: `hostlink_cluster_monitor` kept its `READ`s in flight over a
reset pulse shorter than a cluster clock. It now clears them after any fall of `rst_n` when the
cluster is reset with the hostlink (`cluster_reset` = 1).

Not run: timing of the synchronizers (no timing constraints written for them).

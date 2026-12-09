# hostlink test plan

**What the hostlink must do, which test shows it, and what decides pass or fail.** All testing is
UVM. The specification is [../README.md](../README.md).

## How correctness is decided

| Level | What runs | The hostlink's answer is compared with | Why that is trusted |
|---|---|---|---|
| Link (`src/components/hostlink/`) | Directed and random commands, two clocks at any ratio, host stalls, resets | A prediction from the commands alone: every action on the cluster's ports and every result, in order | The prediction and the cluster model are written from the two specifications and know nothing about the FIFOs or the executor |
| Register front-end (`src/components/hostlink/`, [below](#register-front-end-level)) | `hostlink_regs` in front of `hostlink`, the cluster model behind. A bus agent plays the CPU | Everything above, on the `cmd` and `rsp` wires between the two modules; plus the bus transfers, word by word, against those wires | The bus checks are written from the register table alone and know nothing about how `hostlink_regs` decodes |
| Real cluster | A compiled design run through the hostlink on the cluster's RTL, in the [top-level tests](../../../uvm/README.md) | The design's own RTL, 64 lanes, and a prediction of every result | Done at the top level, 2026-12-05 |

![The UVM environment](../docs/img/tb.svg)

| Class | Clock | Job |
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
`error` and `cycles` of the reference if the reset reaches the cluster model: `error` at 0,
`cycles` at the knob `cycles_at_reset` of `hostlink_cfg`, which the cluster model's count also
starts from (0 by default; the hostlink copies `cycles` whatever its value). So no word may be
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
| H10 | Run a `RUN` of N cycles, stop it on `error`, keep it behind `READ`s | `hostlink_run_test`: N = 0, 1, 2, 3, 9, 10, 57, 200; `error` high in the first, a middle and the last cycle (N = 1, 5, 40); `RUN` right behind 1 to 6 `READ`s and right behind a `WRITE`; `error` high before the `RUN` (N = 0, 3, 5, 9, 13). `hostlink_cycles_test`: the cluster model's count restarts at 0, `ffff_fff0`, `5555_5554`, `aaaa_aaa8` and 0 over resets (`cycles_at_reset`), with `RUN`s of 1, 3 or 20 and 0 after each, so every bit of `cycles` rises and falls in a checked result and the count wraps from `ffff_ffff` to 0 | `RUN` count 0, 1, 2-9, 10+; ended by count, by `error`; `RUN` waited for a `READ` in flight | Scoreboard (starts and results), `a_run_starts`, `a_no_start_reading`, `a_idle_cluster_only` |
| H11 | Hold `LOAD` until the row port is quiet | `hostlink_load_test`: `LOAD` right behind 1 to 6 `READ`s; right behind a `WRITE` and behind 1 to 6 `WRITE`s in a row; `WRITE` and `READ` right behind a `LOAD` | `LOAD` waited for a `READ` in flight; `LOAD` waited for the window after a `WRITE` | `a_load_quiet`, scoreboard |

## Do the tests fail when they should?

`BUG` is a 14-bit parameter of `hostlink` and `hostlink_regs`, one bit per planted bug (`BUG_*`
in `rtl/hostlink_pkg.sv`). Bits 0 to 8 are in `hostlink`; bits 9 to 13 in `hostlink_regs`, see
[the register front-end level](#planted-bugs). The default, 0, is the hostlink as specified.
`make mutants` builds each of bits 0 to 8 and runs two tests on it. Both must catch it, on
every seed (`make mutants SEED=1,2,3`). The two are `hostlink_traffic_test` and
`hostlink_backpressure_test`. `00000000100000` is the exception: it needs a full return buffer,
so its two are `hostlink_backpressure_test` and `hostlink_burst_test`, both built to fill it.

| `BUG` | Planted problem | Expected | Result, 2026-12-05, seed 1: traffic, backpressure |
|---|---|---|---|
| `00000000000001` | Binary pointers in place of Gray | The pointer assertions fire. No mismatch: a simulation has no metastability, so every word still arrives | Caught by both: 0 mismatches; 1,510 and 1,530 assertion errors (`a_wptr_one_bit`, `a_rptr_one_bit`) |
| `00000000000010` | Full flag one word late | A word is overwritten; scoreboard mismatch | Caught by both: 1,516 and 1,482 mismatches; 521 and 780 assertion errors (`a_no_write_when_full`, `a_r_stable`) |
| `00000000000100` | Empty flag one word early | The last word waits for the next one; at the end it is lost | Caught by both: 2 words lost in each (a command and a result), after the watchdog ended the test |
| `00000000001000` | The executor does not wait for the last `done` of a `RUN` | A `RUN` returns the old `cycles`; scoreboard mismatch | Caught by both: 112 and 63 `RUN` results wrong |
| `00000000010000` | The return buffer hands a result to a full result FIFO | The result is lost; scoreboard mismatch | Caught by both: 247 and 32 mismatches (wrong and lost results); 26 and 41 assertion errors (`a_rb_room`, `a_w_stable`) |
| `00000000100000` | A `READ` is issued without a reserved slot | The return buffer overflows when the host stalls: a result is overwritten or lost | Caught by backpressure and burst (2026-12-06, seed 1): 20 and 68 mismatches; 16 and 336 assertion errors (`a_slots`, `a_rb_no_write_full`) |
| `00000001000000` | `start` of a `RUN` while a `READ` is in flight | The cluster model answers that `READ` with its row inverted, and the `RUN`'s result can pass it | Caught by both: 177 and 19 mismatches; 73 and 6 assertion errors (`a_no_start_reading`) |
| `00000010000000` | A `RUN` of N >= 1 runs N + 1 cycles | An extra start; every action after it is out of step | Caught by both: 1,543 and 1,523 mismatches; 38 and 19 assertion errors (`a_run_starts`) |
| `00000100000000` | A `RUN` does not stop when `error` is high | After `error` rises (cycle 150 and cycle 60), a `RUN` of N >= 2 runs N cycles | Caught by both: 1,113 and 1,292 mismatches; 0 assertion errors (no assertion checks the early stop; the scoreboard does) |

On seeds 1 to 8 (`make mutants SEED=1,2,3,4,5,6,7,8`, 2026-12-06) every bug is caught by both of
its tests on all 8 seeds. `hostlink_traffic_test` is not a test of `00000000100000`: it caught
that bug on seeds 1, 4, 6 and 8 and missed it on 2, 3, 5 and 7. Its host stalls are random (1 in
10 clocks, 1 to 120 clocks long), so the return buffer fills only by chance. All 11 tests were
run on that bug on the 8 seeds: backpressure, burst, order and closure caught it on all 8; smoke,
cmds, load, ratio, reset and run on none, since they never fill the return buffer.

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

## Code coverage

What the covergroups cannot show: which RTL lines and which signal bits the tests never exercise.
`make coverage` builds both testbenches (the link level and the
[register front-end level](#register-front-end-level)) again with Verilator's `--coverage-line
--coverage-toggle` in `build/cov/` (the normal builds stay without it, since coverage slows the
simulation), runs every test of `make regress` once on `SEED` (12 at the link level, 7 at the
register front-end level) and merges the 19 data files with
[`tools/coverage.py`](../../../../tools/coverage.py). A line point is one block of statements. A
toggle point is one bit in one direction, so a bit has two. The `cycles` input of `hostlink` and
`hostlink_exec` is in both builds; its points are hit at the link level (`hostlink_cycles_test`),
and points are merged by file and line, so the register front-end level needs no test of its own
for them.

Every point is hit by a test or listed with its reason in
[`coverage_exclude.txt`](coverage_exclude.txt). `make coverage` runs `tools/coverage.py --strict`:
it fails on a point neither hit nor excluded, on an exclusion that excludes nothing and on one
that matches a hit point.

Measured 2026-12-06 from a clean tree (`git clean -xfdq`), `JOBS=2`: `SEED=1` 318 s with both
builds, `build/cov/` 1.7 GB. The same numbers on seeds 2, 3 and 4 (22 s to 23 s each, builds
reused). Measured again on 2026-12-08, `SEED=1`, `JOBS=2`, after `hostlink_regs` version 2: passed,
the same 4 exclusions. Only `hostlink_regs.sv` moved: lines 24 to 27 (the `CMD3` read by op),
toggle points 742 to 750.

| RTL file | Line hit | Line excluded | Line total | Toggle hit | Toggle excluded | Toggle total |
|---|---:|---:|---:|---:|---:|---:|
| `hostlink_pkg.sv` | 0 | 0 | 0 | 0 | 0 | 0 |
| `hostlink_reset.sv` | 3 | 0 | 3 | 8 | 0 | 8 |
| `hostlink_sync.sv` | 3 | 0 | 3 | 34 | 0 | 34 |
| `hostlink_fifo.sv` | 12 | 0 | 12 | 500 | 0 | 500 |
| `hostlink_exec.sv` | 25 | 0 | 25 | 1,440 | 2 | 1,442 |
| `hostlink_rbuf.sv` | 6 | 0 | 6 | 300 | 0 | 300 |
| `hostlink.sv` | 0 | 0 | 0 | 1,334 | 0 | 1,334 |
| `hostlink_regs.sv` | 27 | 0 | 27 | 748 | 2 | 750 |
| Total | 76 | 0 | 76 | 4,364 | 4 | 4,368 |

| Exclusion reason | Points | What |
|---|---:|---|
| Constant by construction | 2 | `late_ack` of `hostlink_regs`: set only with planted bug `BUG_REGS_LATE_ACK` |
| Forbidden by the specification | 2 | `rd_cnt[3]`: the cluster answers every `row_re` 5 clocks later (rule 2), so at most 6 `READ`s are in flight |
| Counter bits a simulation cannot reach | 0 | None. `cycles` is an input here, not a counter: `hostlink_cycles_test` starts the cluster model's count at chosen values, so all 32 bits rise and fall |

## Run it

```bash
make regress                                   # every test, about 8 s after the build
make sim TEST=hostlink_ratio_test SEED=7       # one of them
make mutants                                   # 14 planted bugs, one build each
make mutants SEED=1,2,3                        # the same, every test on 3 seeds
make perf                                      # the measurements
make coverage                                  # line and toggle coverage of the RTL, both levels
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
| 2026-12-06 | Planted bugs on 8 seeds; the tests of planted bug `00000000100000` are now backpressure and burst | `make mutants SEED=1,2,3,4,5,6,7,8` from a clean tree: 13 of 13 planted bugs (9 of `hostlink`, 4 of `hostlink_regs`) caught by both of their tests on all 8 seeds, 208 runs. `make regress SEED=1,2`: 11 of 11 link-level and 7 of 7 register front-end tests passed on both seeds |
| 2026-12-06 | Code coverage closed: `hostlink_cycles_test` (one `RUN` of 65,540), `coverage_exclude.txt`, `make coverage` strict | `make coverage` from a clean tree, `JOBS=2`, seeds 1, 2, 3, 4 each by itself: passed, every point hit or excluded (table above). `make regress SEED=1,2,3,4`: 76 of 76 runs passed (19 tests; `regress-regs` 28 of 28). `make mutants SEED=1`: 13 of 13 bugs caught, 26 of 26 runs |
| 2026-12-06 | `cycles` checked on every bit: the cluster model's count starts from `cycles_at_reset`; `hostlink_cycles_test` restarts it at 0, `ffff_fff0`, `5555_5554`, `aaaa_aaa8`, 0 (replaces the `RUN` of 65,540); no `cycles` exclusions | `make coverage` from a clean tree, `JOBS=2`, seeds 1, 2, 3, 4 each by itself: passed, every point hit or excluded, toggle 4,356 hit, 4 excluded. `make regress SEED=1,2,3,4`: 76 of 76 runs passed (`regress-regs` 28 of 28). `make mutants SEED=1`: 13 of 13 bugs caught, 26 of 26 runs |
| 2026-12-08 | `hostlink_regs` version 2 (sizes proposal, step 2); this level's testbench unchanged | `make regress`, seed 1: 12 of 12 passed; every log identical to the one before the change apart from the run time lines. `make mutants`: 14 of 14 planted bugs caught, the 9 of `hostlink` by both of their tests with the same numbers as above. `make coverage`, `SEED=1`: passed (table above) |
| 2026-12-09 | `ROW_AW` from `LANESIM_AW` (sizes proposal, step 3), `make AW=<n>`; testbench unchanged | `AW` 10, `JOBS=2`: `make regress`, seeds 1 and 2, every row the same as before; at seed 2 all 19 logs identical to the ones before apart from Verilator's run time; `make mutants`: the same, 14 of 14 caught; `make coverage`: lines 76 of 76, toggles 4,364 hit and 4 excluded of 4,368, strict passed. `AW` 12: `make regress`, seeds 1 and 2, 19 of 19 each, both closure tests at 100%; `make mutants AW=12`: 14 of 14 caught (28 runs). `AW` 11: `make regress`, seed 1, 19 of 19 |

The real cluster in place of the model runs in the [top-level tests](../../../uvm/README.md). It
found one gap in this testbench: `hostlink_cluster_monitor` kept its `READ`s in flight over a
reset pulse shorter than a cluster clock. It now clears them after any fall of `rst_n` when the
cluster is reset with the hostlink (`cluster_reset` = 1).

Not run: timing of the synchronizers (no timing constraints written for them).

## Register front-end level

`hostlink_regs` in front of `hostlink`, with the cluster model behind, in a second testbench top
(`regs/tb_hostlink_regs_top.sv`). The link level above stays as it is.

### How correctness is decided

The command and result monitors of the link level sit, passive, on the `cmd` and `rsp` wires
between `hostlink_regs` and `hostlink`. So the scoreboard of the link level predicts, as before,
every action on the cluster's ports and every result. `hostlink_regs_scoreboard` extends it with
the checks of the bus:

1. **Command.** From the bus transfers alone it keeps `CMD0`, `CMD1` and `CMD2` as the register
   table says. Each `CMD3` write that ends queues the command the field table makes of it: op from
   31:30, the low `TILE_W` bits of 29:20, the address in the `LOAD` form or the row form by op,
   the low `DATA_W` bits of `{CMD2, CMD1, CMD0}`. The model is written from the table with shifts
   and masks, not from the RTL. Each command on the `cmd` wires must be the next one, bit for
   bit, in the same clock. None may be missing or extra.
2. **Result.** Each result taken on the `rsp` wires must come with an `RSP1` read that ends in the
   same clock and returns its bits 63:32. Each `RSP0` read must return bits 31:0 of the result
   on the `rsp` wires in its clock. An `RSP1` read with no take, or a take with no `RSP1` read, is
   a mismatch.
3. **Register reads.** `CMD0`, `CMD1`, `CMD2` read back as held (the low `DATA_W` bits, 0
   above); `CMD3` reads the fields of the last push in place (0 after a reset); `STATUS` equals
   `{cmd_ready, rsp_valid}` on the wires in the clock it is read; `SIZES` reads the testbench's
   `TB_SIZES`, which the top passes to the parameter `SIZES` (default `0x0A0AA002`, set with
   `+define+HOSTLINK_REGS_SIZES`).
4. **Waits.** In every clock of a transfer the bus monitor works out from the wires whether it may
   end: `CMD3` write when `cmd_ready`, `RSP0` and `RSP1` reads when `rsp_valid`, the rest at once,
   none while `rst_n` is low or in the first clock after it rises. `bus_ready` must be exactly that.

So a command or a result that is lost, repeated, reordered or changed between the bus and the
wires is a mismatch, and the link-level checks still cover the wires to the cluster.

### Environment

![The UVM environment of the register front-end](../docs/img/tb_regs.svg)

| Class | Clock | Job |
|---|---|---|
| Bus agent | Host | Plays the CPU. Its driver takes the link level's command items and turns each into stores: the data registers the command uses (a `WRITE`: `CMD0`, `CMD1`; a `RUN`: `CMD0`; a `READ`: none; a `LOAD_PROG`: `CMD0` to `CMD2`; a `LOAD_XCHG`: `CMD0`, `CMD1`; another `LOAD`: `CMD0`), then `CMD3`. With probability 25% per field it sets bits above the used width (tile, address, row field, data), which the registers must drop. It reads a result as `RSP0` then `RSP1`. It also does single transfers (any offset, byte enables, data). It holds every transfer until `bus_ready`. Gaps between transfers by knob: 0 is back to back, 4 is the CPU's pace of 5 clocks per access. On a reset it drops `bus_valid`, as the CPU would |
| Bus monitor | Host | Reports every transfer that ends, with its waits and what the wires showed in its clock, every transfer cut by a reset, and every clock in which `bus_ready` was not what the wires allow |
| Command and result monitors | Host | The link level's, passive, on the `cmd` and `rsp` wires |
| Cluster agent | Cluster | The link level's cluster model and monitor |
| `hostlink_regs_scoreboard` | | The link level's scoreboard, plus checks 1 to 4 |
| `hostlink_regs_coverage` | | The covergroups below; the link level's are sampled but not a goal here |

The virtual sequences decide when to read results: a knob keeps up to n results unread (at most
24, the [deadlock limit](../README.md#limits)).

### Requirements

| # | `hostlink_regs` must | Test | Coverage | Checked by |
|---|---|---|---|---|
| R1 | Push exactly the command the bus wrote, once, in order | `hostlink_regs_smoke_test`: each command by hand; every other test | Register x read or write | Checks 1, 3; `a_one_push` |
| R2 | Return each result through `RSP0` and `RSP1`, taken once, in order | Every test | Waits on a result read | Check 2; `a_one_take` |
| R3 | Hold a push while the command FIFO is full and end it in the first clock with room | `hostlink_regs_traffic_test`: random commands at 1:4, 1:1, 4:1 and 10 ns : 13.7 ns, runs of 20 to 200 clocks, so the FIFO fills; gaps 0 to 4 | Waits on a push: 0, 1-3, 4+ | Check 4, `a_push_now`, link-level scoreboard |
| R4 | Hold a result read until a result waits and end it in the first clock it does | `hostlink_regs_wait_test`: `RSP0` and `RSP1` right after a `READ`; after a `RUN` of 1 to 200 clocks; 30 commands behind a long `RUN`, so pushes wait too | Waits on a result read: 0, 1-3, 4+ | Check 4, `a_take_now` |
| R5 | Tell the truth in `STATUS`, so a program can avoid every wait | `hostlink_regs_poll_test`: a program that pushes only when `STATUS` bit 1 is set and reads only when bit 0 is set, at all 4 ratios. The sequence fails if any transfer waits | `STATUS` values 0 to 3 | Check 3, check 4, waits counted |
| R6 | Leave nothing half done when reset comes during a waiting push or read | `hostlink_regs_reset_test`: resets while idle, during a push waiting on a full FIFO, during a read waiting for a result; exact traffic after each | Reset while idle, in a waiting push, in a waiting read | Checks 1 and 2 across the reset; link-level flush; `a_reset_quiet` |
| R7 | Answer other offsets, partial byte enables, writes to read-only registers, reads of `CMD3` and `SIZES` at once, with no effect | `hostlink_regs_access_test`: every offset x read, write and 3 partial byte enables, at random between commands | Byte enable class: read, write, partial | Checks 1, 3, 4 |
| R8 | Reach 100% of the coverage model below | `hostlink_regs_closure_test`: every sequence above in one simulation | All 7 covergroups | The test fails below 100% |

### Coverage model (`regs/env/hostlink_regs_coverage.sv`)

Sampled from the bus monitor.

| Covergroup | Sampled | Bins |
|---|---|---|
| `cg_access` | Every transfer that ends, with byte enables `0000` or `1111` | Register (all 8: `CMD0` to `CMD3`, `STATUS`, `RSP0`, `RSP1`, `SIZES`) x read or write: 16 |
| `cg_push` | Every `CMD3` write that ends | Op (4); load kind (4); a `WRITE` and a `READ` with the row field's top bit (`ROWF_W` - 1) set and clear (4); bits above the used width set in the tile, the `LOAD` address, the row field and the data (4): 16 |
| `cg_push_wait` | Every `CMD3` write | Clocks waited: 0, 1-3, 4+ |
| `cg_rsp_wait` | Every `RSP0` and `RSP1` read | Clocks waited: 0, 1-3, 4+ |
| `cg_status` | Every `STATUS` read | Value 0, 1, 2, 3 |
| `cg_strb` | Every transfer that ends | `0000`, `1111`, any other |
| `cg_reset` | Every fall of `rst_n` | Bus idle; in a waiting `CMD3` write; in a waiting `RSP0` or `RSP1` read |

### Assertions (`sva/hostlink_regs_sva.sv`)

Bound into `hostlink_regs`. A failure is a `uvm_error` with id `HOSTLINK_SVA`.

| Assertion | Checks |
|---|---|
| `a_ready_valid` | `bus_ready` only with `bus_valid` |
| `a_reset_quiet` | `bus_ready`, `cmd_valid`, `rsp_ready` low while `rst_n` is low and in the first clock after |
| `a_one_push` | `cmd_valid` only during a `CMD3` write that has not ended; a push only in the clock that ends it |
| `a_one_take` | `rsp_ready` only during an `RSP1` read that has not ended; a take only in the clock that ends it |
| `a_push_now`, `a_take_now` | A waiting `CMD3` write ends in the first clock with `cmd_ready`; a waiting `RSP0` or `RSP1` read in the first clock with `rsp_valid` |
| `a_cmd_stable` | While `cmd_valid` waits, `cmd` stays the same |

### Planted bugs

`BUG` bits 9 to 13, in `hostlink_regs`. `make mutants` builds each with the second top and runs
`hostlink_regs_traffic_test` and `hostlink_regs_wait_test` on it. Both must catch it by a mismatch.
On seeds 1 to 8 (2026-12-06) both caught each of bits 9 to 12 on all 8 seeds.

| `BUG` | Planted problem | Expected | Result, 2026-12-08, seed 1: traffic, wait |
|---|---|---|---|
| `00001000000000` | A `CMD3` write ends at once; the push happens only if the FIFO has room | A command is lost when the FIFO is full: check 1, check 4 | Caught by both: 48 and 24 mismatches (`bus_ready` while the FIFO was full, the command lost), 48 and 24 assertion errors (`a_one_push`). The program then waits for a result that never comes; a watchdog ends the test |
| `00010000000000` | `RSP0` also takes the result | The take is on `RSP0`, not with the `RSP1` read: check 2 | Caught by both, in the first result read (the `RUN` of 1 every sequence starts with): 1 mismatch, 1 assertion error (`a_one_take`). The `RSP1` read then waits for a result that is gone; a watchdog ends the test |
| `00100000000000` | A store to `CMD1` lands in `CMD0` | Commands carry wrong data: check 1 | Caught by both: 1,008 and 310 mismatches, 0 assertion errors (no assertion sees the data) |
| `01000000000000` | A `CMD3` write ends one clock after its push, with `cmd_valid` still high | Pushed twice: check 1, check 4 | Caught by both, in the first push: 3 mismatches (`bus_ready` a clock late, the extra command), 1 assertion error (`a_one_push`). The extra `RUN`'s result is never read and the program stalls; a watchdog ends the test |
| `10000000000000` | The address of every command is taken in the `LOAD` form: `{CMD3[19:18], CMD3[9:0]}` | A `WRITE` or `READ` with row field bit 10 set, or with bits 19:18 set above the used ones, goes to the wrong row: check 1 | Caught by both: 189 and 79 mismatches (for example `the cmd wires carried WRITE tile 10 row 1605 ...; the bus pushed WRITE tile 10 row 581`), 0 assertion errors (no assertion sees the address) |

All 7 tests on each bug, 2026-12-08, seed 1 (`make mutant-regs-one MUT_MASK=<mask>
MUT_TESTS_REGS="<all 7>"`). Mismatches, then the run time of each test (the `time` column of
`tools/regress.py`). Every run ended by itself.

| Test | Bit 9 | Bit 10 | Bit 11 | Bit 12 | Bit 13 |
|---|---|---|---|---|---|
| `hostlink_regs_smoke_test` | not caught, 0.0 s | 1, 0.1 s | 14, 0.0 s | 33, 0.2 s | 5, 0.0 s |
| `hostlink_regs_traffic_test` | 48, 0.2 s | 1, 0.1 s | 1,008, 0.8 s | 3, 0.2 s | 189, 0.8 s |
| `hostlink_regs_wait_test` | 24, 0.2 s | 1, 0.1 s | 310, 0.3 s | 3, 0.1 s | 79, 0.3 s |
| `hostlink_regs_poll_test` | not caught, 2.2 s | 1, 0.1 s | 1,003, 2.2 s | 3, 0.1 s | 216, 2.2 s |
| `hostlink_regs_reset_test` | 45, 0.2 s | 1, 0.1 s | 606, 0.2 s | 28, 0.1 s | 145, 0.2 s |
| `hostlink_regs_access_test` | not caught, 0.4 s | 1, 0.1 s | 320, 0.3 s | 154, 0.2 s | 233, 0.4 s |
| `hostlink_regs_closure_test` | 68, 0.2 s | 1, 0.1 s | 2,962, 3.4 s | 36, 0.2 s | 668, 3.6 s |

Bit 9 lets a push end at once; the smoke, poll and access programs never push into a full FIFO,
so it changes nothing there. A broken front-end usually leaves the program waiting, as it would
leave a CPU. Each sequence starts with a `RUN` of 1 and its result, read only after `STATUS`
shows it, so a test that then hangs has still checked a `RUN` result and `tools/regress.py`
counts the run.

**Two watchdogs.** The link level's (`hostlink_base_test`) ends a test when no command, port
action or result moves for `+WATCHDOG_US` (100) microseconds. A cluster that keeps running counts
as moving. So `hostlink_regs_base_test` adds a second one: once an error has been reported, a bus
that ends no transfer for `+WATCHDOG_US` microseconds ends the test with a `WATCHDOG` error. It
never acts in a passing test. Without it, `hostlink_regs_access_test` with bit 11 ran for more
than 21 minutes (2026-12-08, stopped by hand) while port actions kept coming. The likely cause,
not traced to the clock: a stray store to `CMD1` landed in `CMD0`, the driver then skipped the
`CMD0` store of a `RUN` whose N it had stored before, and the wires carried a `RUN` whose N was
that random word; the cluster model runs it, one start every few clocks. With the second
watchdog the same run ends after 0.3 s (the table above): 145 us of simulated time, 10 words
still expected. The second watchdog is a new process in the test's run phase, so the random choices of
every register test changed with it (for example `hostlink_regs_traffic_test` checks 142 `RUN`
results instead of 172); the link level's logs are byte for byte the same apart from run times.

### Measurements

`make perf-regs` (`hostlink_regs_perf_test`, not in `make regress`), at the 4 clock ratios of
`make perf`, with the bus back to back and at 5 clocks per access:

| Number | Source |
|---|---|
| Host clocks per `WRITE` (3 stores), a stream of 100 | Bus monitor timestamps |
| Host clocks per `READ` (1 store, 2 loads), one at a time and a stream of 100 with up to 8 unread | Same |
| Host clocks per `RUN` of 1 with the same N (1 store, 2 loads), runs of 1 clock | Same |
| Host clocks and cluster clocks per simulated cycle of the example design: 6 `WRITE`s, `RUN` of 1, 8 `READ`s, then the 9 results, runs of 48 clocks | Same, and the cluster model's starts |

Next to them: the same work with the 93-bit port driven directly, from [Measurements](#measurements). Results, 2026-12-05, seed 1: in
[the hostlink's Numbers](../README.md#numbers). At 1:1, back to back: 3.00 host clocks per
`WRITE`, 18.0 per `READ` one at a time, 3.10 per `READ` in a stream, 15.0 per `RUN`, 102.0 per
simulated cycle (direct: 65.2). At 5 clocks per access: 15.0, 26.0, 15.0, 23.0 and 245.0.

### Run it

```bash
make regress-regs                              # the register front-end's tests only
make sim-regs TEST=hostlink_regs_wait_test SEED=7
make perf-regs                                 # the measurements
```

| Knob | Default | Effect |
|---|---:|---|
| `+BUS_GAP_MIN`, `+BUS_GAP_MAX` | 0, 4 | Host clocks with `bus_valid` low between transfers |
| `+UNREAD=n` | 8 | Results the program leaves unread before it reads one (at most 24) |

The link level's knobs work here too.

### Status

| Date | Code | Result |
|---|---|---|
| 2026-12-05 | Specification and test plan | Not built, not run |
| 2026-12-05 | Bus agent, second top, the link level's scoreboard on the wires, bus checks 1 to 4, smoke test | `hostlink_regs_smoke_test` passed (seed 1): 45 bus transfers, 12 pushes, 6 results, 0 mismatches. The link level's smoke, traffic and reset tests still pass on the changed agents. Other tests not built yet |
| 2026-12-05 | Traffic, wait, poll, reset and access tests; `hostlink_regs_sva` | 6 of 6 tests passed (`make regress-regs`, seeds 1 and 2), 0 mismatches, 0 assertion errors. Poll test: 16,812 transfers, none waited. Closure test and planted bugs not run yet |
| 2026-12-05 | Closure test; 4 planted bugs; each sequence starts with a `RUN` of 1 | 7 of 7 tests passed (`make regress-regs`, seed 1), 0 mismatches, 0 assertion errors, `hostlink_regs_closure_test` at 100% of 6 covergroups (17,141 transfers). `make mutants`: 13 of 13 planted bugs caught, the 9 of `hostlink` by both of their tests with the same numbers as before, the 4 of `hostlink_regs` by both of theirs |
| 2026-12-05 | Measurements (`make perf-regs`) | Ran at 4 clock ratios, 2 bus paces, 0 errors: the numbers above |
| 2026-12-05 | Final check, clean tree (`git clean -xfdq`) | `make regress`, seeds 1 and 2: 11 of 11 link-level and 7 of 7 register front-end tests passed, 0 mismatches, 0 assertion errors, both closure tests at 100%. `make mutants`: 13 of 13 caught by both of their tests. `make lint`, `make synth`, `make depth`, `make fmax`, `make perf-regs` as above; `make lint` in the main directory clean |
| 2026-12-08 | Version 2: `CMD0` to `CMD2` data, `CMD3` push, `SIZES`; driver stores only the data registers a command uses, with bits above the used widths; model from the field table; `cg_push`; `cg_access` over all 8 registers; planted bug `BUG_REGS_LOAD_ADDR`; the second watchdog | `make regress`, seed 1: 7 of 7 passed, 0 mismatches, 0 assertion errors, `hostlink_regs_closure_test` at 100% of 7 covergroups (16,937 transfers); every read of `SIZES` returned `TB_SIZES` = `0x0A0AA002` (check 3). Planted bugs 9 to 13 with all 7 tests: the table above, every run ended by itself. `make coverage`, `make lint`, `make synth`, `make perf-regs`: see Code coverage and [Numbers](../README.md#numbers) |

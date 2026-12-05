# system test plan

**What the system must do, which test shows it, and what decides pass or fail.** All testing is
UVM. The specification is [../rtl/README.md](../rtl/README.md).

This folder is the top level's tests: the parts together, on [`rtl/system.sv`](../rtl/system.sv).
Each part's own tests are in its folder (`tile/uvm/`, `cluster/uvm/`, `hostlink/uvm/`) and test
only that part.

## How correctness is decided

| Level | What runs | Compared with | Why that is trusted |
|---|---|---|---|
| Design | The accumulator (`acc_checked`) split over 2 and over 3 tiles, run by a controller through the hostlink on the cluster, 64 lanes | 64 copies of the design's own RTL in the same simulator (`ref_lanes`), and the design's own `fail*` checks | The reference is the design's source, not a model of LaneSim. The scoreboard is the tile's (`lanes_scoreboard`) |
| Link | Every `RUN` result, every `READ` of a scratch row or of a tile at or above `TILES`, every result lost or extra | A prediction from the commands the controller sent: cycles since reset, the sticky `error`, each tile's first flip-flop row, the bank, and the scratch rows it wrote | Written from the [hostlink](../hostlink/README.md), [cluster](../cluster/README.md) and [tile](../tile/README.md) specifications. It knows nothing about the RTL |
| Boundary | Every clock between the hostlink and the cluster | Assertions (`system_sva`, and the inner parts' own) and toggle coverage | The assertions read only the wires |

![The UVM environment](../docs/img/system_tb.svg)

| Component | From | Job |
|---|---|---|
| Controller (`system_controller`) | New | The stand-in for a main controller CPU. A `uvm_driver` on the system's sequencer. Turns each item into hostlink commands and sends them as `hostlink_cmd_seq` on the command agent's sequencer. Loads the design, runs simulated cycles (one `RUN` of 1, or one `RUN` of N with inputs held), sends directed commands, resets. Turns results back into one `cycle_result` per simulated cycle, and predicts every link result |
| Command agent, result agent | [hostlink](../hostlink/uvm/README.md) | Drive `cmd` and `rsp_ready` on the host clock, with gaps and stalls by knob. Unchanged |
| Cluster monitor (`hostlink_cluster_monitor`) | hostlink | On the boundary: `READ`s in flight, return buffer level and barrier waits (probes), and `row_rvalid` exactly 5 clocks after `row_re`. One change, see [Status](#status) |
| Boundary monitor (`system_boundary_monitor`) | New | Every bit of the boundary on every cluster clock, and each reset with what was in progress |
| Lane stimulus, `batch_seq`, `cycle_item`, `ref_monitor`, `lanes_scoreboard`, `acc_*_stim`, `acc_base_test` | [tile](../tile/uvm/README.md) | As in the cluster's design-level testbench. Compiled unchanged |
| `cluster_map_pkg`, `ref_lanes` | [compiler](../compiler/README.md) | Tiles, rows, inputs and outputs of the split design |
| Scoreboard (`system_scoreboard`) | Extends the tile's | The tile's row compare, plus the link checks. `mismatches` counts both |
| Coverage (`system_coverage`), perf (`system_perf`) | New | From what the monitors saw |

**Why a driver, not a layered sequence.** The design-level sequences (`batch_seq` and the lane
stimulus) run unchanged on a sequencer of `cycle_item`, as on the tile and the cluster. The
controller takes the place of the cluster's design driver one for one. A CPU keeps state between
commands: what it loaded, which result is which. A driver holds that state for the whole test.
Results come back in command order, so the controller does not wait for them. It queues one
expectation per command and sends the next cycle's commands while the last answers are still
coming.

**Scratch rows.** Rows 512 to 1,023 of every tile are the controller's. The design never uses
them (the controller stops the test if it would). Directed tests write and read them between the
design's cycles.

**Resets.** A reset loses every queued word. The controller empties its queue of expectations
as `rst_n` falls; a result after that is an extra one. It then loads the design again and sends
2 cycles with `rst` = 1 in every lane, to the design and to the reference, not compared. After
them every flip-flop of the accumulator holds the same value on both sides.

## Requirements

| # | The system must | Test | Coverage | Checked by |
|---|---|---|---|---|
| S1 | Run the design through the link | `sys_smoke_test`: 10 simulated cycles of the 8 lane tests | | Scoreboard |
| S2 | Run random stimulus on 2 and 3 tiles | `sys_random_test`: 500 cycles, 64 random lanes, on `acc2` and `acc3` | | Scoreboard (rows, 500 `RUN` results) |
| S3 | Work at any clock ratio | `sys_ratio_test`: f_host : f_cluster of 1:1, 1:3, 3:1 and 10 ns : 13.7 ns, 60 cycles each | Clock ratio, 4 bins | Scoreboard |
| S4 | Work with a slow host | `sys_slow_host_test`: result stalls of 1 to 120 host clocks (30% per clock), gaps of 1 to 20 host clocks before 40% of commands, 200 cycles | Result stall of 32+ clocks; command FIFO full | Scoreboard |
| S5 | Run a `RUN` of N cycles with inputs held | `sys_run_test`: 200 `RUN`s, N = 1 to 20 at random. The reference gets the same inputs for N clocks and is compared after the N-th | N: 1, 2-9, 10-20, 21+ | Scoreboard (rows, `cycles` of every `RUN`) |
| S6 | Work after a reset in traffic | `sys_reset_test`: 3 resets during a `RUN` of 20, 3 with `READ`s in flight, 3 pulses of half a cluster clock with `READ`s in flight. After each: load, 2 cycles to align, random stimulus | Reset idle, while busy, with `READ`s in flight | Scoreboard (0 mismatches after each reset, no extra result); `a_reset_on_edge` |
| S7 | Report errors | `sys_error_test`, 3 times: a `READ` of tile `TILES` and of tile 15 returns 0; the next `RUN` of 1 has `error` = 1; a `RUN` of 5 after it stops after 1 cycle. Then a reset | `READ` of a missing tile; `RUN` with `error`; `RUN` of N > 1 stopped after 1 | Scoreboard (link checks) |
| S8 | Keep neighbouring commands right on the real cluster | `sys_neighbour_test`: a `READ` directly behind a `WRITE` of the same row, a `WRITE` directly behind a `READ` of the same row (every tile); a `READ` directly behind `LOAD_FF_BASE` (every tile, both banks); `LOAD_FF_BASE` of every tile directly before a `RUN` (30 cycles); a `WRITE` in the clock before `start` (every cycle); 3 `READ`s of a scratch row directly before a `RUN` (30 cycles); a burst of 30 `READ`s with the host stalled for 600 host clocks | 8 pairs at the boundary, below | Scoreboard (scratch rows, the design's rows) |
| S9 | Reach 100% of the coverage model | `sys_closure_test`: all of the above, smaller, in one simulation, a toggle sweep and one `RUN` of 8,192 | All 7 parts | The test fails below 100% |
| S10 | Keep the boundary rules | Every test | Toggles of the boundary | `system_sva`; `hostlink_sva`, `cluster_sva` and `tile_sva` stay bound in |

`sys_perf_test` measures; it is not in `make regress`.

## Do the tests fail when they should?

`BUGS` is a 3-bit parameter of `system`, one bit per planted wiring bug (`BUG_*` in
[`rtl/system_pkg.sv`](../rtl/system_pkg.sv)). `make mutants` builds each on `acc2` and runs
`sys_random_test`, `sys_run_test` and `sys_neighbour_test`. Each must report mismatches.

| `BUGS` | Planted problem | Result, 2026-12-05, seed 1: random, run, neighbour |
|---|---|---|
| `001` | `row_tile[1]` and `row_tile[0]` swapped | Caught by all 3. Tile 1 becomes tile 2, which does not exist: its rows are not written, reads of it return 0 and `error` rises. Mismatches 30,038, 25,045 and 5,986. Of them wrong design bits 29,538, 24,845 and 5,806; wrong link results 500, 200 and 180 (every `RUN` result has `error` = 1; in the neighbour test also 57 `READ`s of scratch rows). No assertion fires: every access is legal on the wires |
| `010` | `load_sel[1]` tied low | Caught by all 3. Exchange entries are loaded as tile 0's program, and the table length as tile 0's first flip-flop row (15, odd). Mismatches 70,991, 22,968 and 12,937, all design bits. `tile_sva` "ff_base must be even" 29,582, 83,322 and 1,845 times |
| `100` | The hostlink's `done` taken from `busy` | Caught by all 3. A `RUN` of 1 ends one clock after `start`, so its result has the old `cycles`: 500, 200 and 123 wrong `RUN` results. In a `RUN` of N > 1 the next `start` comes while the cluster is busy: 22,774 wrong design bits in the run test, and `system_sva` `a_quiet_while_busy`, `cluster_sva` "start pulsed while the cluster was running" and `hostlink_sva` "touched the cluster while it was busy" 2,069 times each (`hostlink_sva` 189 more on the count of starts). With `RUN`s of 1 every row is right: only the link checks see this bug |

## Coverage model (`system/env/system_coverage.sv`)

Sampled from what the monitors saw and from the controller's link checks.

| Covergroup | Sampled | Bins |
|---|---|---|
| `cg_ratio` | Every command | f_host : f_cluster 1:1, 1:3, 3:1, unrelated |
| `cg_run_n` | Every `RUN` taken | N: 1, 2-9, 10-20, 21+ |
| `cg_pair` | Every cluster clock | `LOAD_FF_BASE` then `start` in the next clock; `LOAD_FF_BASE` then a row access in the next clock; `row_we` then `start`; a `RUN` held by a `READ` in flight (probe); `row_re` behind `row_we` of the same row; `row_we` behind `row_re` of the same row; 6+ `READ`s in flight; return buffer full (probe) |
| `cg_reset` | Every fall of `rst_n` | Nothing in progress; `busy` high; `READ`s in flight |
| `cg_error` | Boundary and link checks | `row_re` of a tile at or above `TILES`; a `RUN` result with `error` = 1, as predicted; a `RUN` of N > 1 that stopped after 1 cycle |
| `cg_host` | Host monitors | A result stall of 32+ host clocks; `cmd_ready` low while a command waits |
| Toggles | Every cluster clock | Each bit of `load_*`, `row_*`, `start`, `busy`, `done`, `error` and `cycles`, rising and falling: 256 of 274 bits, 512 bins |

The coverage is the mean of the 7. Single tests stay below 100% by design.

**Bits not counted: `cycles[31:14]`** (18 bits). Bit k first rises after 2^k simulated cycles
since reset. `sys_closure_test` runs one `RUN` of 8,192 and then resets, which toggles
`cycles[13:0]` both ways. Simulation runs about 13,000 cluster clocks per second, and a simulated
cycle of `acc2` is 54 cluster clocks. Bit 31 would need 2^31 cycles: about 1.2 x 10^11 cluster
clocks, about 100 days (estimate). The bits are left out of the count, and the coverage report
says so.

## Assertions (`sva/system_sva.sv`)

Bound into `system`. A failure is a `uvm_error` with id `SYSTEM_SVA`.

| Assertion | Checks |
|---|---|
| `a_quiet_while_busy` | No `load_we`, `row_we`, `row_re` or `start` while `busy` is high |
| `a_read_answered` | Every `row_re` is answered by `row_rvalid` exactly `HOST_RD_LAT` = 5 clocks later |
| `a_answer_has_read` | Every `row_rvalid` has its `row_re` 5 clocks earlier |
| `a_no_start_reading` | No `start` while a `row_re` is not answered (counted from the wires) |
| `a_reset_on_edge` | The cluster's reset is released in the time step of a `cluster_clk` edge |

`hostlink_sva` (FIFOs, executor, return buffer), `cluster_sva` and `tile_sva` (every tile) stay
bound in. A boundary problem that breaks an inner rule is seen where it happens.

## Measurements

| Number | Run | Source |
|---|---|---|
| Cluster clocks per simulated cycle, `RUN` of 1, and inside one `RUN` of 100. Host clock 10 ns and 30 ns, cluster clock 10 ns. `acc2` and `acc3` | `make perf` (`sys_perf_test`) | `system_perf`: `start` to `done` (running), `start` to the next `start` (per cycle), first `start` to last `done` of the `RUN` of 100 |

Results are in [../rtl/README.md](../rtl/README.md#numbers).

## Run it

From the main directory of the repository:

```bash
make regress                                   # every test on acc2 and acc3
make sim TEST=sys_ratio_test SPLIT=3 SEED=7    # one of them
make mutants                                   # 3 planted wiring bugs, one build each
make perf                                      # the measurements
./build/acc2/uvm/Vtb_system_top +UVM_TESTNAME=sys_random_test +PROG=build/acc2 \
  +HOST_NS=10 +CLUSTER_NS=13.7 +PHASE_NS=2.9
```

Logs go to `build/acc<SPLIT>/logs/`. One build takes about 2 minutes.

| Knob | Default | Effect |
|---|---:|---|
| `+CYCLES=n` | per test | Simulated cycles |
| `+HOST_NS`, `+CLUSTER_NS`, `+PHASE_NS` | 10, 10, 0 | Clock periods and the cluster clock's start, ns |
| `+STALL=p`, `+STALL_MAX=n` | 0, 8 | % chance per host clock that the host stops taking results, and the longest stop |
| `+GAP=p`, `+GAP_MAX=n` | 0, 4 | % of commands sent after a gap, and the longest gap, host clocks |
| `+RUN_MIN=n`, `+RUN_MAX=n` | 1, 1 | N of the `RUN` per simulated cycle |
| `+WATCHDOG_US=n` | 500 | If no command, result or `done` moves for this long, the test reports the link stuck and ends |
| `SEED=n` | 1 | Lane stimulus and every random choice |

`tools/regress.py` reads `cycles` as compared simulated cycles, and `mismatches` as wrong design
bits plus wrong, lost or extra link results.

## Status

| Date | Code | Result |
|---|---|---|
| 2026-12-05 | First RTL and testbench | 9 of 9 tests passed on `acc2` and `acc3` (`make regress`, seeds 1 and 2, clean build), 0 mismatches, 0 assertion errors. `sys_closure_test` at 100% on both. 3 of 3 planted wiring bugs caught by all 3 tests (`make mutants`). `make lint` clean. Measurements: [../rtl/README.md](../rtl/README.md#numbers) |
| 2026-12-05 | Moved to the main directory (`rtl/`, `uvm/`, `Makefile`); `LANES` parameter removed | Clean tree (`git clean -xfdq`). 9 of 9 tests passed on `acc2` and `acc3` (`make regress`, seeds 1 and 2), 0 mismatches, 0 assertion errors, `sys_closure_test` at 100% on both. 3 of 3 planted wiring bugs caught by all 3 tests (`make mutants`, same mismatch counts as above). `make perf`: 75.0, 78.0, 83.0, 87.0; inside a `RUN` of 100: 53.99 and 61.99, unchanged. `make fmax`: `cluster_clk` 149.19 / 150.67 MHz, 6,629 LUT4, 4,764 FF, unchanged. `make lint` clean here and in `tile/`, `cluster/`, `hostlink/`. `tools/check_repo.py` 0 problems. `hostlink/`: 11 of 11 (`make regress`) |

The hostlink's cluster monitor cleared its `READ`s in flight only on a clock edge with `rst_n`
low. A pulse of half a cluster clock falls between two edges. It still resets the real cluster
(the reset is asynchronous), so the monitor expected answers that never came: 15 errors in
`sys_reset_test`. It now also clears after any fall of `rst_n`, as the hostlink's cluster model
already did. The hostlink's own tests use such short pulses only with the cluster on its own
reset, so their results do not change.

Not run: a real soft CPU as the controller; timing of the paths between the two clocks (no
constraints written).

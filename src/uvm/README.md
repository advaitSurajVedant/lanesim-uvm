# system test plan

**What the system must do, which test shows it, and what decides pass or fail.** All testing is
UVM. The specification is [../rtl/README.md](../rtl/README.md).

This repository's tests answer question 1 only: does LaneSim run the design exactly as its RTL
says ([the two questions](../../README.md#two-questions))? A comparison with the design's RTL
checks LaneSim, not the design.

This folder is the top level's tests: the components together. Each component's own tests are in its
folder (`src/components/tile/uvm/`, `src/components/cluster/uvm/`, `src/components/hostlink/uvm/`, `src/components/cpu/uvm/`) and test only that component.

| Level | DUT | Folder | Tests | `make` |
|---|---|---|---|---|
| Tiles + cluster, row level | [`system_cluster`](../rtl/system_cluster.sv), 3 tiles | `system_cluster/` | 9 of the cluster's 10 row-level tests (all but `rows_count_test`), C1 to C8, C10, C11 ([cluster/uvm/README.md](../components/cluster/uvm/README.md)) | `rows-regress` |
| Tiles + cluster, design level | `system_cluster`, `acc2` and `acc3` | `system_cluster/design/` | 5 design-level tests, C9 below | `design-regress` |
| System | [`system`](../rtl/system.sv): the hostlink and `system_cluster` | `system/` | 10 sys tests, S1 to S11 below | `sys-regress` |
| Machine | `lanesim`: the cpu with the firmware, `hostlink_regs` and `system` | `lanesim/` | 13 tests, J1 to J13 [below](#machine-lanesim-lanesim), judged against the design's RTL | `ls-regress` |

`make regress` runs the four in this order.

**Block-to-top reuse.** The row level compiles the cluster's own environment
(`src/components/cluster/uvm/rows/`) unchanged. Only the top module is new:
`system_cluster/tb_system_cluster_rows_top.sv` puts `system_cluster` where the cluster's test
has the cluster alone, and switches the tile responder off (`cluster_agent_cfg.tile_responder`
= 0), so the real tiles answer. Every test, sequence, check and covergroup is the cluster's.

**A tile's `error` in the middle of a run.** A real tile raises `error` in the clock of the
faulty instruction and holds it until reset. That it reaches the cluster is covered by
`rows_error_test` on real tiles (`make rows-regress`): 3 times, one tile runs a `LUT` that breaks
the memory bank rule, the second of its 3 instructions. `cluster_sva`, bound into the cluster
here too, checks the cluster's `error` in the next clock (`a_tile_error_seen`). It counts an
`error` that rises before the tile's `done` (`c_tile_error_in_run`) and one that rises in the
clock of `done` (`c_tile_error_at_done`). A real tile hits only the first: on 2026-12-05, seed 1,
3 hits of `c_tile_error_in_run` and 0 of `c_tile_error_at_done` in both tests, 30 of
`c_tile_access_before_start` in the closure test. With real tiles `rows_closure_test` requires
`c_tile_error_in_run` and `c_tile_access_before_start`, not `c_tile_error_at_done`, which the
tile responder makes in the cluster's own tests. `system_sva` and `system_cluster_sva` have no
cover points.

**A tile's `error` at the host.** That the error then reaches the host is tested with real tiles
under the hostlink (S11, `sys_tile_error_test`) and under the cpu (J11, `ls_tile_error_test`). A
tile error from an illegal program is LaneSim reporting a bad program; it says nothing about the
design. The host sees one bit, `error`, in the `RUN` result ([hostlink](../components/hostlink/README.md),
command 1): it cannot tell which tile raised it. The tests read which tile did through a probe of
`tile_error[k]` inside `system_cluster`.

## Tiles + cluster, design level (`system_cluster/design/`)

The tile's design-level environment with `system_cluster` in the tile's place. These tile classes
are compiled in unchanged from `src/components/tile/uvm/design/`: `lane_stim`, `cycle_item`, `cycle_result`,
`lanes_cfg`, `batch_seq`, `ref_monitor`, `lanes_scoreboard`, `skip_name_check`,
`lanes_base_test`, and every `acc` stimulus, coverage class and test.

| Class | File | Job |
|---|---|---|
| `design_driver` | `design/agent/design_driver.sv` | Loads every `tile<k>/prog.hex`, the first flip-flop rows, `xchg.hex` and the starting rows on the cluster's host side. It reads a line of each file in whole bytes of the word's width, as the [compiler](../components/compiler/README.md) writes it: `IW` and `XW` from the packages. Each cycle: writes the input rows of every tile that reads them, runs, reads the outputs. Counts clocks |
| `design_xchg_word` | `design/agent/design_xchg_word.sv` | A function: an entry of `xchg.hex` (`XW` bits as the table holds it: 30, 32 and 34 at `AW` 10, 11 and 12) as the [load word of a copy entry](../components/cluster/README.md#loading), each field at `cluster_pkg`'s `XL_*`. The driver here and the system level's controller load every entry with it |
| `design_monitor` | `design/agent/design_monitor.sv` | Passive. Collects the output rows, `HOST_RD_LAT` clocks after each read |
| `design_env` | `design/env/design_env.sv` | Driver, monitor, the tile's `ref_monitor` and `lanes_scoreboard`. Named `lanes_env` by a typedef, so the tile's base test builds it |

The map comes from the compiler's `cluster_map_pkg.sv`, which also exports its names as
`design_map_pkg` for the tile's `ref_lanes_if` and `ref_lanes.sv`.

| Split | Tiles x instructions | Programs | Exchange |
|---|---|---|---|
| `acc2` | 2 x 20 | 19, 20 instructions | 15 entries, 1 stall |
| `acc3` | 3 x 16 | 16, 14, 9 instructions | 26 entries, 2 stalls |

On one tile `acc` takes 38 instructions, so neither split fits on fewer tiles.

| # | Tiles and cluster together must | Test | Coverage | Checked by |
|---|---|---|---|---|
| C9 | Run a split design exactly as its RTL | `acc_smoke_test`, `acc_random_test`, `acc_mixed_test`, `acc_corner_test`, `acc_reset_test`, on `acc2` and `acc3` | The design's own coverage (`acc_coverage`) | Scoreboard against the 64 RTL copies, `acc_sva`, `system_cluster_sva` |

Results of 2026-12-05, seed 1 (`make design-regress`). Every test: 64/64 lanes, 0 mismatches,
0 assertion errors.

| Test | Cycles | `acc2`: clocks per cycle | `acc3`: clocks per cycle |
|---|---:|---|---|
| `acc_smoke_test` | 40 | 53 + 39 | 61 + 39 |
| `acc_random_test` | 500 | 53 + 39 | 61 + 39 |
| `acc_mixed_test` | 300 | 53 + 39 | 61 + 39 |
| `acc_corner_test` | 200 | 53 + 39 | 61 + 39 |
| `acc_reset_test` | 300 | 53 + 39 | 61 + 39 |

## System (`system/`)

The rest of this page is the system level: a controller runs the design through the hostlink on
`system_cluster`.

### How correctness is decided

| Level | What runs | Compared with | Why that is trusted |
|---|---|---|---|
| Design | The accumulator (`acc_checked`) split over 2 and over 3 tiles, run by a controller through the hostlink on the cluster, 64 lanes | 64 copies of the design's own RTL in the same simulator (`ref_lanes`), and the design's own `fail*` checks | The reference is the design's source, not a model of LaneSim. The scoreboard is the tile's (`lanes_scoreboard`) |
| Link | Every `RUN` result, every `READ` of a scratch row or of a tile at or above `TILES`, every result lost or extra | A prediction from the commands the controller sent: cycles since reset, the sticky `error`, each tile's first flip-flop row, the bank, and the scratch rows it wrote | Written from the [hostlink](../components/hostlink/README.md), [cluster](../components/cluster/README.md) and [tile](../components/tile/README.md) specifications. It knows nothing about the RTL |
| Boundary | Every clock between the hostlink and the cluster | Assertions (`system_sva`, and the inner components' own) and toggle coverage | The assertions read only the wires |
| Tile errors | Each rise of a tile's `error` (probe of `tile_error[k]`), between two resets | The tiles the controller's model names: those whose program, loaded by the controller, breaks a rule of the tile before its `EDGE`. Each must rise while `busy` is high | Written from the [tile's errors](../components/tile/README.md#errors). It knows nothing about the RTL |

![The UVM environment](../../docs/img/system_tb.svg)

| Class | From | Job |
|---|---|---|
| Controller (`system_controller`) | New | The stand-in for a main controller CPU. A `uvm_driver` on the system's sequencer. Turns each item into hostlink commands and sends them as `hostlink_cmd_seq` on the command agent's sequencer. Loads the design (each copy entry in its load word, `design_xchg_word`), runs simulated cycles (one `RUN` of 1, or one `RUN` of N with inputs held), sends directed commands, resets. Turns results back into one `cycle_result` per simulated cycle, and predicts every link result |
| Command agent, result agent | [hostlink](../components/hostlink/uvm/README.md) | Drive `cmd` and `rsp_ready` on the host clock, with gaps and stalls by knob. Unchanged |
| Cluster monitor (`hostlink_cluster_monitor`) | hostlink | On the boundary: `READ`s in flight, return buffer level and barrier waits (probes), and `row_rvalid` exactly 5 clocks after `row_re`. One change, see [Status](#status) |
| Boundary monitor (`system_boundary_monitor`) | New | Every bit of the boundary on every cluster clock, and each reset with what was in progress |
| Tile-error monitor (`system_tile_monitor`) | New | Each rise of a tile's `error` (probe `system_probe_if`), with `busy` at that clock, and each fall of `rst_n` |
| Lane stimulus, `batch_seq`, `cycle_item`, `ref_monitor`, `lanes_scoreboard`, `acc_*_stim`, `acc_base_test` | [tile](../components/tile/uvm/README.md) | As at the design level above. Compiled unchanged |
| `cluster_map_pkg`, `ref_lanes` | [compiler](../components/compiler/README.md) | Tiles, rows, inputs and outputs of the split design |
| Scoreboard (`system_scoreboard`) | Extends the tile's | The tile's row compare, plus the link checks and the tiles in error. `mismatches` counts all three |
| Coverage (`system_coverage`), perf (`system_perf`) | New | From what the monitors saw |

**Why a driver, not a layered sequence.** The design-level sequences (`batch_seq` and the lane
stimulus) run unchanged on a sequencer of `cycle_item`, as on the tile and at the design level
above. The controller takes the place of `design_driver` one for one. A CPU keeps state between
commands: what it loaded, which result is which. A driver holds that state for the whole test.
Results come back in command order, so the controller does not wait for them. It queues one
expectation per command and sends the next cycle's commands while the last answers are still
coming.

**Scratch rows.** The upper half of every tile's rows is the controller's: from `ROWS` / 2 up,
rows 512 to 1,023 at `AW` 10, 2,048 to 4,095 at `AW` 12. The design never uses them (the
controller stops the test if it would). Directed tests write and read them between the design's
cycles, so they reach the top address bit at every `AW`: `sys_neighbour_test` takes the first
row of the upper half as a first flip-flop row and reads it back as a pair, and the closure
test's toggle sweep writes and reads the last row.

**Resets.** A reset loses every queued word. The controller empties its queue of expectations
as `rst_n` falls; a result after that is an extra one. It then loads the design again and sends
2 cycles with `rst` = 1 in every lane, to the design and to the reference, not compared. After
them every flip-flop of the accumulator holds the same value on both sides.

### Requirements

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
| S9 | Reach 100% of the coverage model | `sys_closure_test`: all of the above, smaller (S11 with one cause per tile), in one simulation, a toggle sweep and one `RUN` of 8,192 (32,768 in `make coverage` on `acc2`, `+LONG_RUN`) | All 7 components | The test fails below 100% |
| S10 | Keep the boundary rules | Every test | Toggles of the boundary | `system_sva`; `hostlink_sva`, `cluster_sva` and `tile_sva` stay bound in |
| S11 | Report a tile's `error` to the host, then run the design again after a reset | `sys_tile_error_test`, for every tile and 2 causes: `LOAD_PROG` puts one bad instruction before the tile's `EDGE` (an unknown opcode 3 to 15; a `LUT` with one source outside its memory bank); a `RUN` of 1 has `error` = 1 and one more cycle; a `RUN` of 5 stops after 1 cycle; then a reset, the design loaded again, random stimulus. 70 cycles | `RUN` result with a tile's `error` | Scoreboard: link checks; the tiles in error (only that tile, raised while `busy`); the rows after the reset |

`sys_perf_test` measures; it is not in `make regress`.

## Do the tests fail when they should?

`BUGS` is a 10-bit parameter of `lanesim`, `system` and `system_cluster`, one bit per planted
wiring bug (`BUG_*` in [`rtl/system_pkg.sv`](../rtl/system_pkg.sv)). Bits 0 to 4 and 9 are below;
bits 5 to 8, in `lanesim`, are in [Machine](#planted-problems). The tables name a mask by its
low bits: `001` is `10'b0000000001`. `make mutants` builds each and runs
the tests below. Each must report mismatches. Then it changes one exchange entry
(`system_cluster/flip_entry.py`) of `acc2` and of `acc3` and runs `acc_mixed_test`
(`make fault-demo`). Results of 2026-12-05, seed 1. On seeds 1 to 8
(`make mutants SEED=1,2,3,4,5,6,7,8`, 2026-12-06) each of the 5 bugs and both changed exchange
entries were caught by every listed test on all 8 seeds, 136 runs.

The cluster's own planted bugs ([cluster/uvm/README.md](../components/cluster/uvm/README.md)) are not built
here: `system_cluster` does not pass a `BUGS` parameter to the cluster.

Bits 0 to 2, between the hostlink and the cluster: `system` on `acc2`, `sys_random_test`,
`sys_run_test` and `sys_neighbour_test`.

| `BUGS` | Planted problem | Result: random, run, neighbour |
|---|---|---|
| `001` | `row_tile[1]` and `row_tile[0]` swapped | Caught by all 3. Tile 1 becomes tile 2, which does not exist: its rows are not written, reads of it return 0 and `error` rises. Mismatches 30,038, 25,045 and 5,986. Of them wrong design bits 29,538, 24,845 and 5,806; wrong link results 500, 200 and 180 (every `RUN` result has `error` = 1; in the neighbour test also 57 `READ`s of scratch rows). No assertion fires: every access is legal on the wires |
| `010` | `load_sel[1]` tied low | Caught by all 3. Exchange entries are loaded as tile 0's program, and the table length as tile 0's first flip-flop row (15, odd). Mismatches 70,991, 22,968 and 12,937, all design bits. `tile_sva` "ff_base must be even" 29,582, 83,322 and 1,845 times |
| `100` | The hostlink's `done` taken from `busy` | Caught by all 3. A `RUN` of 1 ends one clock after `start`, so its result has the old `cycles`: 500, 200 and 123 wrong `RUN` results. In a `RUN` of N > 1 the next `start` comes while the cluster is busy: 22,774 wrong design bits in the run test (22,974 mismatches with the 200 `RUN` results), and 6,396 assertion errors there: `system_sva` `a_quiet_while_busy`, `cluster_sva` "start pulsed while the cluster was running", `hostlink_sva` "touched the cluster while it was busy". With `RUN`s of 1 every row is right: only the link checks see this bug |

The mismatch counts of bits 0 to 2 are the same as before the tiles left the cluster.

Bits 3 and 4, between the cluster and the tiles: `system_cluster` with 3 tiles,
`rows_random_test` and `rows_stall_test`; `system_cluster` on `acc2`, `acc_random_test`
(`make mutant-sc`). The numbers are from 2026-12-09, seed 1. `rows_random_test`'s two counts
replace those of 2026-12-05 (90,708 and 11,689): the test has changed since.

| `BUGS` | Planted problem | Result: rows random, rows stall, `acc_random_test` |
|---|---|---|
| `01000` | The row read data of tiles 0 and 1 swapped on the way to the cluster | Caught by all 3. Mismatches 70,783, 20,690 and 75,246 (0 of 64 lanes pass). No assertion fires: every access is legal on the wires |
| `10000` | Every tile gets tile 0's first flip-flop row | Caught by all 3. Mismatches 22,431, 2,214 and 59,114. `tile_sva` "a LUT writes flip-flop row ... with nb = 0" 603, 110 and 9,000 times: a tile's flip-flop rows overlap its other rows |
| `xchg.hex` | Bit 0 of entry 0's `dst_row` flipped: a mailbox is never filled | Caught on both splits by `acc_mixed_test`: 7,250 mismatches on `acc2`, 7,472 on `acc3`, 56 of 64 lanes. The 8 lanes that pass run `acc_idle_stim`, which never enables the accumulator |

Bit 9, between the tiles and the cluster: `system` on `acc2`, `sys_tile_error_test` only (`make
mutant-sys MUT_MASK=1000000000`). No other planted bug breaks the path from a tile's `error` to
the host, and no other test makes a tile raise `error` through the hostlink.

| `BUGS` | Planted problem | Result: `sys_tile_error_test` |
|---|---|---|
| `1000000000` | Tile 0's `error` tied low on the way to the cluster | Caught (2026-12-07, seed 1): 4 mismatches, all `RUN` results. For tile 0 and each cause, the `RUN` of 1 came back with `error` = 0 and the `RUN` of 5 ran 5 cycles with `error` = 0. The probe still saw tile 0 raise `error` while busy: the tile set is right, only the host's view is wrong. No assertion fires. Seeds 1 to 8 (`make mutant-sys MUT_MASK=1000000000 SEED=1,2,3,4,5,6,7,8`): caught on all 8, 4 mismatches each |

## Coverage model (`system/env/system_coverage.sv`)

Sampled from what the monitors saw and from the controller's link checks.

| Covergroup | Sampled | Bins |
|---|---|---|
| `cg_ratio` | Every command | f_host : f_cluster 1:1, 1:3, 3:1, unrelated |
| `cg_run_n` | Every `RUN` taken | N: 1, 2-9, 10-20, 21+ |
| `cg_pair` | Every cluster clock | `LOAD_FF_BASE` then `start` in the next clock; `LOAD_FF_BASE` then a row access in the next clock; `row_we` then `start`; a `RUN` held by a `READ` in flight (probe); `row_re` behind `row_we` of the same row; `row_we` behind `row_re` of the same row; 6+ `READ`s in flight; return buffer full (probe) |
| `cg_reset` | Every fall of `rst_n` | Nothing in progress; `busy` high; `READ`s in flight |
| `cg_error` | Boundary and link checks | `row_re` of a tile at or above `TILES`; a `RUN` result with `error` = 1, as predicted; a `RUN` of N > 1 that stopped after 1 cycle; a `RUN` result with `error` = 1 from a tile's `error` |
| `cg_host` | Host monitors | A result stall of 32+ host clocks; `cmd_ready` low while a command waits |
| Toggles | Every cluster clock | Each bit of `load_*`, `row_*`, `start`, `busy`, `done`, `error` and `cycles`, rising and falling: 256 of 274 bits, 512 bins |

The coverage is the mean of the 7. Single tests stay below 100% by design.

**Bits not counted: `cycles[31:14]`** (18 bits). Bit k first rises after 2^k simulated cycles
since reset. `sys_closure_test` runs one `RUN` of 8,192 and then resets, which toggles
`cycles[13:0]` both ways. Simulation runs about 13,000 cluster clocks per second, and a simulated
cycle of `acc2` is 54 cluster clocks. Bit 31 would need 2^31 cycles: about 1.2 x 10^11 cluster
clocks, about 100 days (estimate). The bits are left out of the count, and the coverage report
says so.

## Assertions

`sva/system_sva.sv` is bound into `system`, `sva/system_cluster_sva.sv` into `system_cluster`.
A failure is a `uvm_error` with id `SYSTEM_SVA` or `SYSTEM_CLUSTER_SVA`.

| Assertion | Checks |
|---|---|
| `a_quiet_while_busy` | No `load_we`, `row_we`, `row_re` or `start` while `busy` is high |
| `a_read_answered` | Every `row_re` is answered by `row_rvalid` exactly `HOST_RD_LAT` = 5 clocks later |
| `a_answer_has_read` | Every `row_rvalid` has its `row_re` 5 clocks earlier |
| `a_no_start_reading` | No `start` while a `row_re` is not answered (counted from the wires) |
| `a_reset_on_edge` | The cluster's reset is released in the time step of a `cluster_clk` edge |

`system_cluster_sva`, between the cluster and every tile k. It reads the tile outputs the
cluster does not use, so it holds only with real tiles.

| Assertion | Checks |
|---|---|
| `a_busy_after_start` | Tile k's `busy` is high in the clock after `tile_start` |
| `a_busy_has_start` | Tile k's `busy` rises only in the clock after `tile_start` |
| `a_read_valid` | Tile k's `row_rvalid` is high `ROW_RD_LAT` = 4 clocks after `tile_row_re[k]`, the clock the cluster takes the row |
| `a_valid_has_read` | Every `row_rvalid` of tile k has its `tile_row_re[k]` 4 clocks earlier |
| `a_quiet_while_busy` | No `tile_row_we[k]`, `tile_row_re[k]` or `tile_prog_we[k]` while tile k's `busy` is high |

`hostlink_sva` (FIFOs, executor, return buffer), `cluster_sva` and `tile_sva` (every tile) stay
bound in, at every level. A boundary problem that breaks an inner rule is seen where it happens.

## Measurements

| Number | Run | Source |
|---|---|---|
| Clocks per simulated cycle, `system_cluster` driven directly, `acc2` and `acc3` | `make perf` (`acc_random_test` at the design level) | `design_driver`: running and host I/O clocks |
| Cluster clocks per simulated cycle, `RUN` of 1, and inside one `RUN` of 100. Host clock 10 ns and 30 ns, cluster clock 10 ns. `acc2` and `acc3` | `make perf` (`sys_perf_test`) | `system_perf`: `start` to `done` (running), `start` to the next `start` (per cycle), first `start` to last `done` of the `RUN` of 100 |

Results are in [../rtl/README.md](../rtl/README.md#numbers).

## Machine: `lanesim` (`lanesim/`)

**State: stage 2 built and run (2026-12-06).** The UVM testbench is the judge: it runs the
design's original Verilog in Verilator, 64 copies, beside the machine, and compares row by row.
Stage 1 judged the machine by its pins only. Results are in [Status](#status).

The image is the compiled design only. The firmware writes random inputs, runs, reads the
outputs and reports ([fw/README.md](../fw/README.md)); it holds no expected values. The
testbench computes everything it expects from the image, the plan and the reference.

| | Question 1 | Question 2 |
|---|---|---|
| The question | Does LaneSim run the input RTL exactly as the RTL says? | Is the input RTL itself right? |
| Answered here by | This testbench: Verilator beside LaneSim, checks K0 to K5. A bug planted in LaneSim (its RTL wiring, or the compiler's output) must show as a mismatch | The design's own checks (`fail*` outputs), which the firmware reports as code 4. LaneSim adds none |
| A bug in the input design (`accbug2`) | LaneSim and Verilator agree: 0 mismatches | The design's check fires: code 4, at the step the reference says |
| Shown by | `make mutants` (planted bugs) | `ls_design_bug_test` |

### How correctness is decided

| # | Check | Compared | When |
|---|---|---|---|
| K0 | Load | Every tile's program memory and first flip-flop row (at the tile's `cfg_ff_base`), the exchange table and its length, read through the hierarchy, against the image. Every load of `SIZES` the bus monitor sees, against the machine's sizes word the plan model computes (`machine_sizes`: the tiles, `AW` and depths the testbench builds `lanesim` with) | At the first `RUN` of a run; `SIZES` at every load, in every run |
| K1 | Commands | Every command on the wires between `hostlink_regs` and the hostlink (the hostlink's passive command monitor) against the next command the image and the plan call for: op, tile, address, data. None missing at the end, none extra. A run that must end with code 1, detail 1 or 2 (a bad mark or sizes word) sends no command at all: nothing is loaded | Every command; the end of a refused run |
| K2 | Rows | Every flip-flop's current row on its home tile, every mailbox copy of it on another tile, and every output row, read through the hierarchy, against the reference: 64 lanes | At the first `RUN` (flip-flops and mailboxes: the starting rows), then after every simulated cycle, inside a `RUN` of N too |
| K3 | Results | Every `RUN` result (`error` 0, `cycles` the plan's total since reset) and every `READ` result against the reference's output at the step's end | Every result the firmware takes |
| K4 | End | `pass` with `value` equal to the sum the testbench computes from the reference's outputs; or `fail` with code 4 and the first step at whose end the reference's `fail*` outputs show a 1; `fault` 0. In every run whose mark and sizes word the stream monitor saw taken: code 1, detail 2 exactly when the plan model's accept rule (`sizes_case`, written from [fw/README.md](../fw/README.md#what-it-does)) refuses that word on this machine | The end |
| K5 | Counts | Simulated cycles seen in the machine equal the plan's total; every result taken; no command missing | The end |

Every mismatch message names what differs in the design's words: the flip-flop's or output's
name, the tile and row, the lane, both values, the simulated cycle and the step. The scoreboard
counts each check apart and prints the sum as `mismatches` for `tools/regress.py`.

K1 compares the fields the hostlink and the cluster use: `WRITE` tile, row field and
`data[63:0]`; `RUN` `data[31:0]`; `READ` tile and row field; `LOAD` the kind and, per kind, the
tile, address and word bits the [cluster](../components/cluster/README.md#loading) takes (for a
copy entry the low `RW` and `TW` bits of its 4 fields at `XL_*`; the bits above hold what the
firmware's earlier commands left in `CMD0` to `CMD2`).

A row's place in a tile comes from the image's first flip-flop row and the
[tile's rule](../components/tile/README.md#flip-flops-and-the-bank-bit), with `bank` taken as the
testbench's own count of simulated cycles since reset, modulo 2. The testbench never reads the
tile's `bank` register.

### The plan model

`lanesim_plan`, written from [fw/README.md](../fw/README.md) (one step, the generator, the sum,
the order of commands), not from `main.c`. Given the image and the plan (`seed`, `steps`,
`run_max`) it gives:

| Output | Used by |
|---|---|
| The command list the firmware must send: the image's `LOAD`s and starting-row `WRITE`s, then per step the input `WRITE`s, `RUN` N and the output `READ`s | K1 |
| Per step: N, and the 64-bit value of every input bit. An input bit with no rows gets no draw; the reference gets 0 for it | The reference sequence, K1 |
| From the reference's outputs: every `READ` result, the sum, the end (pass, or code 4 and its step), the total of simulated cycles | K3, K4, K5 |
| Code 2 and its detail for a plan the firmware must refuse | K4 |
| The machine's sizes word, and the accept rule for an image's sizes word (`machine_sizes`, `sizes_case`) | K0, K4, the sequences (a compared run must have an image the rule takes), `cg_sizes` |

The image does not say which input bit a group of input rows belongs to (a bit with no rows is
left out). The model takes that from the compiled map, `cluster_map_pkg` (`IN_WR_*`).

### The reference

| Part | Does |
|---|---|
| `ref_lanes.sv` | The compiler's 64 copies of the original Verilog, with `ff_vec`: every flip-flop of every lane by name. It never passes through LaneSim's compiler or tiles |
| Reference agent | Sequencer, driver and monitor, standard UVM. The driver sets one copy's inputs and makes one reference clock edge per item. The monitor samples the outputs before the edge (as the tile's `ref_monitor`: the value at the edge) and the flip-flops before and after it |
| `lanesim_ref_seq` | Plays the plan model's steps on the reference sequencer: N items per step, the step's inputs held |
| Timing | The reference runs on its own strobes, not on the machine's clocks, and finishes a run's plan before the machine leaves reset. The scoreboard queues what its monitor reports and compares when the machine gets there |

**A reset of the machine is a power cycle of the simulated design.** A Verilator instance cannot
be put back to its start. So `tb_lanesim_top` holds `REF_COPIES` fresh references (parameter,
default 4, `+define+LANESIM_REF_COPIES=n`), and each compared run after a reset takes the next
one. A test that needs more ends with a fatal error that names the parameter. A run that is not
compared takes none.

**Starting state.** A flip-flop with no initial value starts at 0 in LaneSim (its starting
rows). The reference starts the same way only with Verilator's defaults: `--x-initial unique` at
build time and `+verilator+rand+reset+0` at run time give every variable 0. The build must not
use `--x-initial fast`, and a run must not pass `+verilator+rand+reset+1` or `+2`. K2 at the
first `RUN` checks it.

### The machine's side

| Part | From | Job |
|---|---|---|
| Probe interface (`lanesim_probe_if`) | New, wired in `tb_lanesim_top` | The cluster's `start` and `done`, the cluster clock and `rst_n`, and a backdoor object per tile and for the cluster that reads memories through the hierarchy (program memory, state memory banks, `cfg_ff_base`, exchange table and length). Nothing drives a wire inside `lanesim` |
| Cycle monitor (`lanesim_cycle_monitor`) | New, passive | Each reset; at the first `start` after a reset, the load (K0) and the starting rows; at every `done` of the cluster (every tile done, the exchange finished), the rows K2 needs |
| Command and result monitors | [hostlink](../components/hostlink/uvm/README.md), passive, unchanged | K1, K3, K5 |
| Pin monitor (`lanesim_pin_monitor`) | Stage 1 | K4 |
| Bus monitor (`lanesim_bus_monitor`) | New, passive, on the cpu's external bus (`cpu_if`) | Each transfer that ends, named by the register `bus_addr[4:2]` decodes to: K0's loads of `SIZES` |
| Stream agent (`cpu_stream_agent`) | [cpu](../components/cpu/uvm/README.md), unchanged | Drives `img_*`; its monitor feeds the coverage of gaps |

### What a sequence says per run

The image, the plan, the stream's gaps, and whether the run is compared. A run whose image or
plan is refused is not compared: K4 checks the expected code alone. A run cut by a reset is not
compared and has no end. A run whose image is not the build's design (another tile count) is not
compared. Stage 1's `same_as` and `differs_from` stay as extra pin checks in `ls_again_test`.

`tools/regress.py`: `cycles` is the simulated cycles compared (K2), `lanes ok` the lanes with no
K2 or K3 mismatch, `mismatches` K0 to K5 together, `checks` the check-output bits read as 1.

![The machine's UVM environment](../../docs/img/lanesim_tb.svg)

| Class | From | Job |
|---|---|---|
| `lanesim_image` | Stage 1 | The image's words and sections: the sizes word, each copy entry as its load word and as the entry the table holds; copies with an instruction (`with_instr`) or the sizes word (`with_sizes`) changed and the sum made right |
| `lanesim_bus_monitor`, `lanesim_bus_obs` | New | The bus monitor above |
| `lanesim_plan` | New | The plan model above |
| `lanesim_ref_item`, `lanesim_ref_driver`, `lanesim_ref_monitor`, `lanesim_ref_agent`, `lanesim_ref_seq` | New | The reference agent and its sequence |
| `lanesim_cycle_monitor`, `lanesim_cycle_obs` | New | The machine's side |
| `lanesim_scoreboard` | Rewritten | K0 to K5; the words taken since the reset, which `ls_reset_test` reads to cut a run in the stream |
| `lanesim_coverage` | New, replaces stage 1's counters | Subscribers on the monitors; 7 to 9 covergroups |
| `lanesim_perf` | New | Clocks per simulated cycle (`make perf`) |
| `lanesim_*_vseq` | Stage 1, extended | Reset, stream, reference, interrupt, expected end |

### Requirements

One testbench build per design and tile count, because the reference is compiled in.

| Design | RTL | Tiles | Split (`lsc.py`) | Answers |
|---|---|---:|---|---|
| `acc2` | `acc_checked`: the 4-bit accumulator with its checks | 2 | `--tile-instr 20` | Questions 1 and 2 |
| `acc3` | The same | 3 | `--tile-instr 16` | Questions 1 and 2 |
| `accbug2` | `acc_checked` around the accumulator with a planted bug | 2 | `--tile-instr 20` | Question 2 only shows the bug (J8) |
| `mac4` | `mac12`, the compiler's test design (`compiler/tests/designs/mac/`): a 12-bit multiply-accumulate, 463 LUTs, 28 flip-flops, 26 input bits, 28 output bits | 4 | `--tile-rows 570` | Question 1 only: `mac12` has no `fail*` output, so it holds no check of its own |
| `mac12x6` | 6 copies of `mac12` side by side, sharing only `clk`, `clr` and `en` (`compiler/tests/designs/mac/mac12x6.v`, what `many_v(6)` of the compiler's `scale.py` writes): 168 flip-flops, 146 input bits, 168 output bits. Built at `AW` 12 only: it does not fit 2 tiles of fewer rows | 2 | `--tiles 2`, nothing forced | Question 1 only, as `mac4`. The design whose rows reach the top address bits on the machine |

**`mac4`, the split and how it is tested** (2026-12-07). `mac12` has no check of its own, so
`mac4` shows question 1 only.

| Item | What |
|---|---|
| Split | `lsc.py --tiles 4 --tile-rows 570` (`make ls-images`). No `--tile-instr` spreads `mac12` over 4 tiles: the logic of `acc[27]` alone needs 419 instructions; below 419 the split is refused, from 419 up it takes at most 3 tiles (at 419: 413, 418, 419 instructions and one `EDGE`). Rows are the tighter limit: `--tile-rows` 566 to 581 gives 4 tiles, 564 and 565 need 5, 582 and up 3. 570 is inside 566 to 573, where the split is the same. Measured with `src/components/compiler/lanesim/split.py` on 2026-12-06 (UTC, as every date of `mac4` on this page; the runs were on 2026-12-07). The same command gave the same `image.hex`, `xchg.hex`, `cluster_map_pkg.sv`, `ref_lanes.sv` and `map.json` twice (`cmp`) |
| Tiles | Instructions 378, 401, 411, 419; LUTs 377, 399, 406, 411 (1,593 for a design of 463); flip-flops 18, 4, 2, 4; mailboxes 0, 18, 22, 24; first flip-flop rows 472, 528, 552, 544 |
| Logic on more than one tile | 402 of the 463 LUTs: 337 on all 4 tiles, 54 on 3, 11 on 2; 61 on one tile only |
| Exchange | 64 entries, 0 stalls |
| Image | 5,254 words; per step 104 input `WRITE`s, one `RUN`, 28 output `READ`s |
| Tests | J1 `ls_smoke_test`, J2 `ls_run_test` with `+STEPS=16`, J3 `ls_long_test` with `+STEPS=3`, J11 `ls_tile_error_test` on tile 3 only (`+ERR_FIRST_TILE=3`), `+MAX_CLOCKS=4000000` for all four (`make ls-regress`). At full length (64 and 12 steps, J11 on all 4 tiles) in `make ls-long`, step `main-ls-long` of the full level (`make check-full`). The other tests check the firmware, the stream, resets and refused images, which do not depend on the design's size |
| Checks | K0 to K5 unchanged. K4's branch for code 4 cannot apply: `mac12` has no `fail*` output, so every compared run must end with `pass` and the sum |
| Coverage | No new bins. Tiles 2 and 3, the program length and the rows per step are fixed by the image: every run of `mac4` hits them, so such bins would measure nothing. The 6 groups and `cg_mailbox` are built as for any split design |
| Planted bugs | Bits 0, 3 and 4 on `mac4`, results [below](#planted-problems-results). The tile's forwarding bugs are tile parameters, out of reach of `lanesim`'s `BUGS` |

| # | The machine must | Test | Builds | Checked by |
|---|---|---|---|---|
| J1 | Run the design exactly as its RTL: 8 steps of 1 cycle | `ls_smoke_test` | `acc2`, `acc3`, `mac4` | K0 to K5 |
| J2 | The same over many steps and cycles, the stream with gaps | `ls_run_test`: 64 steps of 1 to 16 cycles, gaps of 1 to 200 clocks before 20 % of the words | `acc2`, `acc3`, `mac4` | K0 to K5 |
| J3 | Long runs: every cycle inside a `RUN` of N is compared | `ls_long_test`: 12 steps of 1 to 256 cycles | `acc2`, `acc3`, `mac4` | K0 to K5 |
| J4 | Give the same answer after a reset; each run compared on a fresh reference | `ls_again_test`: 3 runs, back to back, with gaps, another seed | `acc2` | K0 to K5; the same `value`, then another |
| J5 | Refuse a changed image, a wrong tile count (both directions), a bad plan; then run the good image, compared | `ls_image_test`: the image of the other tile count (code 1, detail 2: its sizes word has another tile count); one bit flipped (code 1, detail 8); `steps` = 0 (code 2, detail 2); `run_max` = 3 (code 2, detail 3); the good image | `acc2`, `acc3` | K4; K1 (no command before the refusal); K0 to K5 on the good image |
| J6 | Recover from a reset in the stream, in a `LOAD`, with a `RUN` in flight and with `READ`s in flight; the run after each is compared | `ls_reset_test` | `acc2` | K0 to K5 on the 4 runs after the resets |
| J7 | Work at other clock ratios | `ls_ratio_test`: f_host : f_cluster 1:1, 1:3, 3:1 | `acc2` | K0 to K5 |
| J8 | Show a bug in the input design as question 2 only | `ls_design_bug_test`: 0 mismatches against Verilator, code 4 at the step the reference says | `accbug2` | K0 to K5 |
| J9 | Reach 100 % of the coverage model | `ls_closure_test`; fails below 100 %. Its last 5 runs are J13's 5 refused sizes words | `acc2`, `accbug2` | Coverage |
| J10 | Show a trap on `fault` | `ls_fault_test`: a program of one illegal instruction (`lanesim/ls_fault.S`, built with the cpu's `sw/`) given by `+FW`, twice (a reset between) | `acc2` | `fault` 1, `done` 0 |
| J11 | Report a tile's `error` as the firmware's specification says: code 3, the step ([fw/README.md](../fw/README.md#reports)); then run the good image, compared | `ls_tile_error_test`: for every tile and 2 causes, the build's image with one instruction before the tile's `EDGE` made bad (as S11) and the sum made right again (`lanesim_image::with_instr`, as `ls_image_test` and `ls-fault-image` change images); then the good image, 8 steps. `mac4`: tile 3 only in `make ls-regress` (`+ERR_FIRST_TILE=3`), all 4 tiles in `make ls-long` | `acc2`, `acc3`, `mac4` | K4: `fail`, code 3, detail 1, only that tile in `error` (probe); K0 to K5 on the good image |
| J13 | Refuse an image whose sizes word does not fit the machine, before anything is loaded ([fw/README.md](../fw/README.md#what-it-does)); take one whose depths are below the machine's | `ls_sizes_test`: the build's image with its sizes word changed and the sum made right again (`lanesim_image::with_sizes`, as J11 changes an instruction): (a) the tile count + 1, (b) `AW` + 1, (c) the program depth's log2 + 1 over the machine's, (d) the table depth's log2 + 1, (e) one bit outside the four fields, at random. Each: code 1, detail 2, no command. Then the good image, compared. The image taken with smaller depths is every normal run of `acc2` (program depth 20, log2 5) and `acc3` (16, log2 4) on the machine's 1,024 (log2 10) | `acc2`, `acc3` | K4 (the end, and the accept rule against the model); K1 (no command); `cg_sizes`; K0 to K5 on the good image |
| J12 | Answer at every address `hostlink_regs` decodes: its registers repeat every 32 bytes from `0x8000_0000` ([rtl/README.md](../rtl/README.md#lanesim)) | `ls_mirror_test`: a program in place of the firmware (`lanesim/ls_mirror.S`, `+FW`) `WRITE`s and `READ`s a row through the registers at `0x8000_0000` + 2^k, k = 5 to 30, and writes the sum of the words read to `VALUE`, after `VALUE` = all ones. Between the `WRITE` and the `READ` it stores the inverted words to `CMD0` and `CMD1`, so the row's value is in no register and the result must come from the tile. Twice (a reset between) | `acc2` | K4: `pass`, the sum computed in the sequence, no tile in `error` |

**An image is for one tile count.** The image's sizes word holds its tile count, and the firmware
compares it with `SIZES` before its first `LOAD` ([fw/README.md](../fw/README.md#what-it-does)):
the `acc2` image on a 3-tile machine, and the `acc3` image on 2 tiles, end with code 1, detail 2,
with no command sent (J5). Before the sizes word (stage 1, 2026-12-06) both loaded and ended with
code 3 at step 1. The rule is in [fw/README.md](../fw/README.md#limits) and the
[compiler's](../components/compiler/README.md#limits).

### Coverage model (`lanesim/env/lanesim_coverage.sv`)

Subscribers on the monitors, sampling SystemVerilog `covergroup`s (`option.per_instance = 1`,
named bins). The coverage is the mean of `get_coverage()` of the groups built for the design: the
first 7 always, `cg_mailbox` when the design has mailboxes (`N_MBOX` > 0), `cg_bug` only for a
design with a planted bug (`accbug2`). So the mean is over 8 groups on `acc2`, `acc3` and `mac4`,
and 9 on `accbug2`. The class judges nothing and steers nothing. The report gives each group's percentage
and the groups below 100 %; Verilator 5.055 has no query for a single bin, so the bins not hit
are not listed.

| Group | Sampled from | Bins |
|---|---|---|
| `cg_run_n` | Command monitor, every `RUN` | N: 1, 2 to 9, 10 to 99, 100 and more |
| `cg_gap` | Stream monitor, every word taken | Gap before it: 0, 1 to 5, 6 and more clocks |
| `cg_end` | Pin monitor | pass, codes 1, 2, 3; code 3 with a tile in `error` at the end (probe) |
| `cg_sizes` | Stream monitor, the second word taken after a reset (the sizes word) | The first reason the plan model's accept rule refuses it on this machine: another tile count, another `AW`, a deeper program, a deeper table, a reserved bit set. A word the rule takes is not sampled: every normal run of `acc2` and `acc3` is one, so a bin for it would measure nothing |
| `cg_reset` | Command and result monitors, every fall of `rst_n` | In the stream (no command in progress), in a `LOAD`, a `RUN` in flight, `READ`s in flight |
| `cg_outputs` | Result monitor, every `READ` of an output row | One coverpoint over 2 x output bit + value: every output bit read as 0 and as 1 in some lane. The value 1 of a check output is an `ignore_bins` (a `with` clause on `out_bit_is_check`) |
| `cg_rst_en` | Command monitor, the input `WRITE`s of a step | The 4 values of `rst`, `en` in some lane of a step |
| `cg_mailbox` | Cycle monitor | A mailbox row that differs from its value in the cycle before. Not built when `N_MBOX` = 0 |
| `cg_bug` | Pin and result monitors | Code 4; any check output read as 1. Built only on `accbug2` |

Verilator 5.055 builds two forms for the outputs: an array of covergroups
(one per output bit, declared in a package) and one covergroup with a `with` clause. It refuses a
covergroup argument in a bin's values ("Non-constant expression in bin range"), so the array
would need two covergroup types, with and without the bin for 1. The one covergroup needs none.

### Assertions

`sva/lanesim_sva.sv`, bound into `lanesim`. A failure is a `uvm_error` with id `LANESIM_SVA`.
`cpu_sva`, `hostlink_regs_sva`, `hostlink_sva`, `system_sva`, `system_cluster_sva`, `cluster_sva`
and `tile_sva` stay bound in.

| Assertion | Checks |
|---|---|
| `a_one_end` | `pass` and `fail` are never high together |
| `a_end_has_done` | `pass` or `fail` only with `done` |
| `a_end_holds` | Once `done` is high, `done`, `pass`, `fail` and `value` hold until reset |
| `a_fault_holds` | Once `fault` is high it holds until reset |
| `a_no_take_in_reset` | `img_ready` is low while the cpu's reset is low |

### Planted problems

| Planted in | What | Must show as | Run by |
|---|---|---|---|
| LaneSim's RTL | Each of the 10 wiring bugs of `system_pkg`, one build each | Mismatches (K0 to K5) in at least 2 tests each (bit 9: in `ls_tile_error_test`, the only test that makes a tile raise `error`), the checks that caught each named | `make ls-mutants` |
| The compiler's output | The `acc2` image with one exchange entry changed and its sum made right again (`system_cluster/flip_entry.py`, as `make fault-demo` does for `xchg.hex`) | K0 or K2 mismatches | `make ls-fault-image` |
| The input design | `accbug2` | No mismatch; code 4 (J8) | `make ls-design-bug` |
| LaneSim's RTL, on `mac4` | Wiring bugs 0, 3 and 4, one build each | Mismatches in J1, J2, J3 (`mac4`'s lengths) on seeds 1 to 4 | `make ls-mutants` |

`make mutants` runs them all, after the planted bugs of the levels above, which still run where
stage 1 caught them.

### Decisions the specification left open

| Decision | Choice | Why |
|---|---|---|
| Where the backdoor objects live | In `lanesim_cfg` (`tile_probe[$]`, `cluster_probe`), made in `tb_lanesim_top`; the probe interface carries `start`, `done`, the clock and `rst_n` only | A class with hierarchical paths must be declared in the top module. An interface cannot hold it |
| When the cycle monitor reads rows | 3 cluster clocks after `start` or `done` (`+SETTLE=n`) | The last exchange entry lands 1 clock after `done`. With 0, K2 shows 8 false mismatches on `acc2`; 1 and 2 give 0. Reads are forked, so a `start` inside the wait is still seen |
| A field named `design` | `lanesim_cfg.dname` | `design` is a keyword in Verilator 5 |
| The cut "with `READ`s in flight" | A reset at the first host clock where the oldest result to come is a `READ`'s | The specification names no count. The log line `CUT` gives the results still to come |
| "A check output read as 1" | One bin of `cg_bug`: any check output read as 1. `cg_bug` (with code 4) is built and counted only on `accbug2` | `accbug2` breaks the reset rule only: `fail[1]` and `fail[2]` never fire there |
| `ls_image_test`'s order | The other tile count first, then the flipped bit, the bad plans, the good image | Before the sizes word the 3-tile case needed a machine fresh from power-on. Now it loads nothing; the order stays so the runs after it are as before |
| The accept rule's tests | One test, `ls_sizes_test`, with the 5 cases as runs of one sequence, then the good image | As `ls_image_test` tests the other refused images: one run each, the sum made right so only the sizes word differs |
| The reserved bit of case (e) | One of the 12 bits outside the four fields, at random per seed | The spec names none; the firmware compares them all at once |
| Where the machine's sizes word is checked | K0, from a new passive bus monitor on the cpu's bus | The machine's testbench had no bus monitor. The cpu's own pin monitor reports every clock; this one reports only the transfers that end |
| "Nothing loaded" | No command at all on the hostlink's command port in a run that ends with code 1, detail 1 or 2 | The firmware sends nothing before its first `LOAD`; a `WRITE` or `RUN` there would be wrong too |
| `ls_closure_test` | 2 compared runs with the bins' stimuli, then the refused images and the resets | Fewest runs that reach 100 % on `acc2` and `accbug2` |
| The perf numbers | The same definitions as `system_perf`: per cycle `start` to the next `start`; inside a `RUN` of 100 first `start` to last `done`, over 100 | Comparable with the system level |

### Measurements

| Number | Run | Source |
|---|---|---|
| Host clocks and cluster clocks per simulated cycle with `RUN` of 1 per step, and inside a `RUN` of 100, `acc2` and `acc3`, host and cluster clock 10 ns | `make perf` (`ls_perf_test`) | `lanesim_perf`, from the command and cycle monitors. The plan for the `RUN` of 100 is 1 step with `run_max` 128 and the first seed whose N is 100 |
| What the CPU as the controller costs per step | Same | Against the system level's 75 cluster clocks |
| Simulation time of each test and of `make regress` | `make regress` | `tools/regress.py`'s time column, wall clock |

Results, 2026-12-09, seed 1, host and cluster clock 10 ns (`make ls-perf LS_DESIGN=acc2`, `acc3`,
`mac4`, the builds of `make ls-regress`). Version 1 of the software interface in brackets
(2026-12-06 and 2026-12-07):

| Number | `acc2` | `acc3` |
|---|---:|---:|
| Cluster clocks per simulated cycle, `RUN` of 1 per step (16 steps) | 3,430.00 (3,542.00) | 3,438.00 (3,550.00) |
| Same, inside one `RUN` of 100 | 53.99 (53.99) | 61.99 (61.99) |
| The system level, host on the hostlink, `RUN` of 1 | 75.0 | 83.0 |
| What the CPU as the controller costs per step, over the system level | 3,355 (3,467) | 3,355 (3,467) |

| Number | `mac4` |
|---|---:|
| Cluster clocks per simulated cycle, `RUN` of 1 per step (16 steps) | 19,804.00 (20,588.00) |
| Same, inside one `RUN` of 100 | 500.99 (500.99) |
| The cluster's formula: longest program 419 + 64 rows copied + 0 stalls + 16 | 499 |
| Host clocks from reset to `done`, `ls_smoke_test` (5,254 words, 8 steps of 1 cycle; host 10 ns, cluster 7.3 ns), `make ls-regress` | 445,185 (473,999, 5,190 words) |

The image takes about 288,000 of those host clocks: 445,185 less 8 steps of about 19,666
(310,000 in version 1). A step costs 5.8 times `acc2`'s 3,430: it sends 104 input `WRITE`s, one
`RUN` and 28 `READ`s. How the 19,804 clocks divide between them is not measured.

A step sends the same stores as in version 1 (`WRITE` 3, `RUN` 2, `READ` 1). It costs 112 clocks
less on `acc2` (21 commands) and 784 less on `mac4` (133 commands), about 5 to 6 clocks per
command: the version 2 driver has fewer instructions per command (`ls_write` 12 in place of 14,
`ls_read` 11 in place of 13, from the disassembly of both builds). Loading costs one more store
per instruction and one less per first flip-flop row and table length, and is still faster:
`acc2`'s image about 23,000 host clocks (24,200 in version 1), `mac4`'s about 288,000 (310,000).

Host clocks equal cluster clocks here (both 10 ns). The firmware's step is about 46 times the
system level's: the cost is the CPU's bus accesses, not the cluster. Inside a `RUN` of N the CPU
waits, so the machine runs at the system level's speed.

| Test | `acc2` | `acc3` | `accbug2` | Simulated cycles compared, `acc2`, seed 1 |
|---|---:|---:|---:|---:|
| `ls_smoke_test` | 2.8 to 2.9 s (3.0 s) | 3.5 s (3.6 s) | | 8 |
| `ls_run_test` | 15.0 to 15.3 s (15.0 s) | 17.7 to 17.8 s (17.9 s) | | 617 |
| `ls_long_test` | 6.6 to 7.0 s (6.6 s) | 8.2 to 8.8 s (8.0 s) | | 1,239 |
| `ls_again_test` | 9.2 to 9.3 s (9.3 s) | | | 52 |
| `ls_image_test` | 7.3 to 7.5 s (8.9 s) | 9.5 s (10.4 s) | | 19 |
| `ls_sizes_test` | 5.2 to 5.3 s | 6.0 to 6.1 s | | 19 |
| `ls_reset_test` | 15.5 to 15.8 s (16.0 s) | | | 76 |
| `ls_ratio_test` | 9.0 to 9.5 s (9.5 s) | | | 98 |
| `ls_closure_test` | 17.5 to 17.7 s (17.1 s) | | 14.3 to 14.6 s (13.3 s) | 707 |
| `ls_fault_test`, run twice | under 0.1 s | | | 0 |
| `ls_tile_error_test` | 8.8 to 9.0 s (8.8 s) | 15.0 to 15.4 s (14.9 s) | | 19 (the good image after; 14 on seed 2) |
| `ls_mirror_test` | 0.3 to 0.4 s (0.4 s) | | | 0 |
| `ls_design_bug_test` | | | 1.9 to 2.1 s (1.7 s) | 5 (`accbug2`) |
| Build of the testbench, `JOBS=2` (2026-12-06) | 172 s | 190 s | 178 s | |

Times are wall clock from `tools/regress.py`, seeds 1 and 2, `JOBS=2`, 2026-12-09 (`make
ls-regress SEED=1`, then `SEED=2`: 48 of 48 runs passed). In brackets `main` before the sizes
work (version 1 of the software interface), seed 1, the same machine, the same day. Build times
from Verilator's report and the build log's timestamps, 2026-12-06, not measured again. `make check JOBS=2` took 2,440 s, of it 1,574 s for `make regress`
(2026-12-06, before `mac4`; with `mac4`, `JOBS=3`, see [Status](#status), 2026-12-07).

`mac4`, clean tree, 2026-12-07, `JOBS=3`, seed 1 (seeds 1 to 4: 24 of 24 passed, 0 mismatches,
0 assertion errors, 0 `UVM_ERROR`; `make ls-one LS_DESIGN=mac4 SEED=1,2,3,4` 563 s with the
build, `make ls-long SEED=1,2,3,4` 811 s). The first 4 rows are of version 2 of the software
interface, 2026-12-09, seeds 1 and 2. The `make ls-long` rows are of version 2 too, 2026-12-09,
seed 1, `JOBS=2`, with a second build running on the same machine (373 s for its 4 tests). The
build time is of version 1, not measured again:

| Test on `mac4` | Drives | Time, seeds 1 to 4 | Simulated cycles compared, seed 1 | Host clocks to `done`, seed 1 |
|---|---|---:|---:|---:|
| `ls_smoke_test` (2026-12-09, seeds 1 and 2) | 8 steps of 1 cycle | 26.3 to 26.4 s | 8 | 445,185 (473,999 in version 1) |
| `ls_run_test`, `+STEPS=16` (`make ls-regress`, 2026-12-09, seeds 1 and 2) | 16 steps of 1 to 16 cycles, gaps | 40.8 to 42.8 s | 113 | |
| `ls_long_test`, `+STEPS=3` (`make ls-regress`, 2026-12-09, seeds 1 and 2) | 3 steps of 1 to 256 cycles | 25.1 to 29.7 s | 464 | |
| `ls_tile_error_test`, `+ERR_FIRST_TILE=3` (`make ls-regress`, 2026-12-09, seeds 1 and 2) | Tile 3, 2 causes, then the good image | 60.5 to 61.6 s | 16 to 20 | |
| `ls_run_test`, 64 steps (`make ls-long`, 2026-12-09, seed 1) | As J2 | 105.0 s | 525 | 1,777,593 (1,847,141 in version 1) |
| `ls_long_test`, 12 steps (`make ls-long`, 2026-12-09, seed 1) | As J3 | 67.8 s | 1,822 | 1,185,824 (1,217,770 in version 1) |
| Build of the testbench, `JOBS=3` | | 146 s | | |

In `ls_run_test` at 64 steps, seed 1, the checks compared K0 1,679, K1 10,342, K2 63,092, K3
1,856 values; in `ls_long_test` at 12 steps K2 218,732. All right.

`mac12x6` at `AW` 12, 2 tiles, 2026-12-09, `JOBS=2`, one make at a time (`make regress AW=12`,
seeds 1 and 2; `make ls-perf AW=12 LS_DESIGN=mac12x6`). The compiler (`lsc.py --aw 12 --tiles 2`,
3 min 39 s) puts 2,616 LUTs, 2,629 instructions and 4,086 of 4,096 rows on tile 0 (its first
flip-flop row 3,176), and 431 LUTs, 432 instructions and 628 rows on tile 1. 14 copy entries, 0
stalls, a 9,928-word image, 172 input rows and 168 output rows (the firmware takes 256 each). The
tests take the arguments of `mac4`: `+MAX_CLOCKS=4000000` each, `+STEPS=16` for `ls_run_test`
and `+STEPS=3` for `ls_long_test`. The runs used at most 47 % of that limit.

| Test on `mac12x6` | Drives | Time, seeds 1 and 2 | Simulated cycles compared, seeds 1 and 2 | Host clocks to `done`, seeds 1 and 2 |
|---|---|---:|---:|---:|
| `ls_smoke_test` | 8 steps of 1 cycle | 109.3 to 113.4 s | 8 | 1,011,420 |
| `ls_run_test`, `+STEPS=16` | 16 steps of 1 to 16 cycles, gaps | 192.6 to 209.4 s | 150 and 121 | 1,861,136 and 1,803,212 |
| `ls_long_test`, `+STEPS=3` | 3 steps of 1 to 256 cycles | 159.5 to 178.0 s | 397 and 469 | 1,482,141 and 1,622,004 |

| Number | `mac12x6`, `AW` 12 |
|---|---:|
| Cluster clocks per simulated cycle, `RUN` of 1 per step (16 steps), host and cluster clock 10 ns | 59,648.00 |
| Same, inside one `RUN` of 100 | 2,660.99 |
| The cluster's formula: longest program 2,629 + 14 rows copied + 0 stalls + 16 | 2,659 |
| The same design at `AW` 10, `scale.py --aw 10 --tiles 16 --copies 6` (a prediction, not run) | 7 tiles, 424 to 754 LUTs each, 4,530 LUTs run, 108 rows copied, longest program 755: 880 clocks |

How the 1,011,420 host clocks of `ls_smoke_test` divide between loading the 9,928-word image
and the 8 steps is not measured.

### At another `AW`

`make regress AW=<n>`, 2026-12-09, `JOBS=2`, one make at a time. At `AW` 10 nothing changed:
every per-test line of seeds 1 and 2 (the time column aside) is the one of commit 3d27e25.

| `AW` | Seed | Tests passed | Mismatches | Closure tests | Wall clock | Against `AW` 10, the same seed |
|---:|---:|---:|---:|---|---:|---|
| 12 | 1 | 66 of 66 | 0 | 100.0 % (5 of 5) | 3,577 s with the builds (`AW` 10: 2,629 s) | The 63 shared tests: the same cycles, lanes, mismatches and checks. 19 lines differ in coverage only (row level 5, system level 14; 0.1 to 4.5 points) |
| 12 | 2 | 66 of 66 | 0 | 100.0 % (5 of 5) | 1,320 s (`AW` 10: 861 s) | The same; 17 lines differ in coverage only (row level 3, system level 14) |
| 11 | 1 | 63 of 63 | 0 | 100.0 % (5 of 5) | 2,300 s with the builds | The same cycles, lanes, mismatches and checks. 16 lines differ in coverage only (row level 4, system level 12) |

The coverage per test moves at the row and system levels because some of it follows the
packages' sizes. The row level's table and run-length bins end at `XCHG_DEPTH`, 1,024 or 4,096.
The system level's toggle coverage of the boundary counts the bits of the load address, the load
word and the row field, which follow `AW`: 274 bits at `AW` 10, 288 at `AW` 12. The machine's 24
shared tests give the same line at `AW` 10, 11 and 12.

Planted problems at `AW` 12, seed 1, one build each, the 23 targets of `AW` 10 with `AW=12`
(`make mutant-sys` for bits 0, 1, 2 and 9, `mutant-sc` for bits 3 and 4, `fault-demo` on 2 and 3
tiles, `mutant-ls` for the 10 bits on `acc2` and for bits 0, 3 and 4 on `mac4`, `ls-fault-image`,
`ls-design-bug`): every test listed at `AW` 10 caught its problem. The lines are those of `AW` 10
(the time and coverage columns aside), except three:

| Planted bug | Test | Wrong values at `AW` 10 | At `AW` 12 | Why |
|---|---|---:|---:|---|
| Bit 3 at the row level | `rows_random_test`, `rows_stall_test` | 70,783 and 20,690 | 324,190 and 82,399 | The cluster's `rows_host_vseq` reads every row of every tile, and a tile has 4 times the rows |
| Bit 4 at the row level | `rows_random_test`, `rows_stall_test` | 22,431 and 2,214 | 44,691 and 135 | Not traced. The tests draw rows and first flip-flop rows from a tile's range, which is 4 times larger |
| Bit 7 on `acc2` | `ls_again_test` | 256 | 25 | With `in_valid` tied high the firmware takes words the stream does not offer. At `AW` 12 it refuses the image after 20 commands (code 1) |

### Planted problems, results

Version 2 of the software interface, clean tree, 2026-12-09, seed 1, one build each (`make
mutant-ls MUT_MASK=<mask>` for the 10 masks, `make ls-fault-image`, `make ls-design-bug`). Every
listed test failed with `FAULT CAUGHT`; the testbench without a planted problem passes them all.
Checks are those with at least one mismatch; numbers are wrong of compared in `ls_smoke_test`.

Against version 1 (2026-12-06, seed 1) the same tests catch each bug with the same wrong counts.
What moved: K4 compares 2 items per end in place of 1 (the accept rule), K0 one more per load of
`SIZES` (58 in place of 57), and bit 6 (see below). Seeds 2 to 8 were run in version 1 only
(`make mutants SEED=1,2,3,4,5,6,7,8`, 2026-12-06): every listed test caught its planted problem
on all 8 seeds, 480 runs, and `ls_design_bug_test` ended on all 8 with 0 mismatches and the
design's check.

| Planted | Caught by | Checks | `ls_smoke_test` |
|---|---|---|---|
| Bit 0, tile numbers swapped | 7 of 7 | K2, K3, K4, K5 | K2 2 of 68, K3 1 of 1, K4 1 of 2, K5 2 of 4 |
| Bit 1, `load_sel[1]` low | 7 of 7 | K0, K2, K3, K4 | K0 32 of 58, K2 265 of 334, K3 34 of 72, K4 1 of 2 |
| Bit 2, `done` from `busy` | 7 of 7 | K3, K4, K5 | K3 1 of 1, K4 1 of 2, K5 2 of 4 |
| Bit 3, row read data swapped | 7 of 7 | K2, K3, K4 | K2 143 of 334, K3 35 of 72, K4 1 of 2 |
| Bit 4, one first flip-flop row | 7 of 7 | K0, K2, K3, K4, K5 | K0 1 of 58, K2 8 of 106, K3 4 of 18, K4 1 of 2, K5 2 of 4 |
| Bit 5, `bus_ready` high | 7 of 7 | K4, K5 | K4 1 of 2, K5 3 of 4 |
| Bit 6, `bus_addr[4]` low | 8 of 8: the 7 and `ls_mirror_test` (version 1, 2026-12-07, seeds 1 to 8: K4 2 of 2 each) | K0, K4, K5 | K0 1 of 1, K4 2 of 2, K5 3 of 4: `SIZES` read as 0, code 1, detail 2 |
| Bit 7, `in_valid` high | 2 of 2 (`ls_run_test`, `ls_again_test`) | K1, K4, K5 | Not run. `ls_run_test`: K1 15 of 20, K4 1 of 2, K5 3 of 4 |
| Bit 8, `pass` and `fail` swapped | 7 of 7 | K4 | K4 1 of 2 |
| Bit 9, tile 0's `error` low (version 1, 2026-12-07, seeds 1 to 8: caught on all 8) | 1 of 1 (`ls_tile_error_test`) | K4 | Not run. `ls_tile_error_test`: K4 2 of 10: the 2 runs with tile 0 bad end with code 4 and with `pass` in place of code 3; tile 0's own `error` (probe) is high in both |
| `acc2`'s image, exchange entry 0 bit 0 changed, sum made right (`make ls-fault-image`) | 2 of 2 (`ls_smoke_test`, `ls_run_test`) | K2, K3, K4, K5 | K2 9 of 144, K3 2 of 27, K4 1 of 2, K5 2 of 4. K0 0 of 58: it compares with the image |
| `accbug2`, a bug in the design (`make ls-design-bug`) | Not a mismatch: 0 of 0 wrong in every check | None | `ls_design_bug_test`: code 4, 6 check bits read as 1 |

On `mac4`, clean tree, 2026-12-07, seeds 1 to 4 (`make mutant-ls LS_DESIGN=mac4 MUT_MASK=<mask>
SEED=1,2,3,4`), one build each, 36 runs: every one `FAULT CAUGHT`. The tests are `mac4`'s:
`ls_smoke_test`, `ls_run_test` (16 steps), `ls_long_test` (3 steps). Mismatches per run, version
1. Version 2 (2026-12-09, seed 1, the same 3 masks): the seed 1 rows are the same to the number,
and `ls_tile_error_test`, now in `mac4`'s list, catches each too (442, 1,390 and 3 mismatches
for bits 0, 3 and 4), 12 runs:

| Planted on `mac4` | Why this one | Seed | Smoke | Run | Long | Checks |
|---|---|---:|---:|---:|---:|---|
| Bit 3, row read data of tiles 0 and 1 swapped | The exchange reads its 64 sources through it | 1 | 740 | 9,638 | 38,358 | K2, K3, K4 |
| | | 2 | 755 | 13,889 | 17,493 | K2, K3, K4 |
| | | 3 | 755 | 10,191 | 21,698 | K2, K3, K4 |
| | | 4 | 743 | 8,402 | 10,236 | K2, K3, K4 |
| Bit 4, every tile gets tile 0's first flip-flop row | The bank rule places every flip-flop row from it; `mac4`'s 4 first rows differ | 1 | 3 | 3 | 3 | K0 only; `tile_sva` 616, 8,701, 35,728 |
| | | 2 | 3 | 3 | 3 | K0 only; `tile_sva` 616, 12,551, 16,324 |
| | | 3 | 3 | 3 | 3 | K0 only; `tile_sva` 616, 9,240, 20,251 |
| | | 4 | 3 | 3 | 3 | K0 only; `tile_sva` 616, 7,623, 9,625 |
| Bit 0, tile numbers 1 and 2 swapped | On 4 tiles both tiles exist: no access is an error, only rows show it | 1 | 225 | 3,332 | 13,907 | K2, K3, K4 |
| | | 2 | 224 | 4,924 | 6,320 | K2, K3, K4 |
| | | 3 | 231 | 3,555 | 7,883 | K2, K3, K4 |
| | | 4 | 221 | 2,934 | 3,721 | K2, K3, K4 |

- **Bit 3** leaves 0 to 30 of 64 lanes right. In `ls_smoke_test`, seed 1: K2 572 of 1,052, K3 167 of 232.
- **Bit 4 changes no output on `mac4`.** On `acc2` it did (K2 8, K3 4). Here every tile's own
  flip-flop rows lie above tile 0's first row 472, so the bank bit still applies to them, and
  the rows from 472 to a tile's own first row are written and read in the same cycle. K0 sees
  the 3 wrong `cfg_ff_base` values (528, 552, 544 read as 472); `tile_sva` sees LUTs write rows
  it takes for flip-flop rows with `nb` = 0. K2, K3, K4 show nothing.
- **Bit 0** is seen by the rows: K2, then K3 and the end (K4 1 of 1); K5 0 of 4. On `acc2` the
  same bug sends tile 1's accesses to tile 2, which does not exist there, and `error` rises.

The 7 tests are `ls_smoke_test`, `ls_run_test`, `ls_long_test`, `ls_again_test`,
`ls_image_test`, `ls_reset_test` and `ls_ratio_test`. Bit 6 also runs `ls_mirror_test` (J12),
which uses the same registers at other addresses. Bit 7 runs only the 2 tests with long
gaps (see below). K1 shows only bit 7: the other bugs change no command the firmware sends
before the end. Bits 5, 6 and 8 end the run before any result is compared, so only K4 and K5
show them; bit 6 also K0 since version 2.

**Bit 6 with version 2 of the registers.** With `bus_addr[4]` tied low, `STATUS`, `RSP0`, `RSP1`
and `SIZES` (`0x10` to `0x1C`) land on `CMD0` to `CMD3`. The firmware's first access is its load
of `SIZES`, which reads `CMD3`: 0 after a reset. So every run of the firmware ends with code 1,
detail 2, before any command: K0 sees `SIZES` read as 0, K4 the end and the accept rule, K5 the
missing commands. In `ls_reset_test` no run reaches its cut point, so each cut waits its 400,000
host clocks (93 s in all). `ls_mirror_test` does not read `SIZES`: its `RSP0` and `RSP1` loads
read `CMD1` and `CMD2`, so no result is taken, and it fails on its sum (K4 2 of 2). Measured
2026-12-09, seed 1. The sentence of [rtl/README.md](../rtl/README.md#planted-wiring-bugs) on bit 6
stays true.

### Planted wiring bugs, stage 1 (pin level)

Bits 5 to 8 of `BUGS` ([rtl/README.md](../rtl/README.md#planted-wiring-bugs)), judged by the pins
only, before stage 2. 2026-12-06, seed 1, one build each:

| Bit | Bug | Caught by | The ends seen |
|---:|---|---|---|
| 5 | `bus_ready` tied high | 5 of 5 | Code 3, step 1, in every run: a `RUN` result read before it came |
| 6 | `bus_addr[4]` tied low | 5 of 5 | Code 3, step 1, in every run: `RSP0` and `RSP1` land on `CMD0` and `CMD1` |
| 7 | `in_valid` tied high | `ls_run_test`, `ls_again_test` (2 listed). Not by `ls_smoke_test`, `ls_image_test`, `ls_design_bug_test` | Code 1 with detail 2 or 3 in the runs with long gaps: the cpu read a word during a gap |
| 8 | `pass` and `fail` swapped | 5 of 5 | Every end with the wrong pin |

Bit 7 shows only when the cpu reads `IN_DATA` while no word is offered. Between two reads the
firmware sends the word on (3 bus stores for a `LOAD`), so a back-to-back stream, or gaps of up
to 5 clocks (the first version of these tests), always has the next word ready: 0 of 5 tests
caught it. The gaps of up to 200 clocks in `ls_run_test` and `ls_again_test` catch it.

## Code coverage

What the covergroups cannot show: which RTL lines and which signal bits the tests never exercise.
The top level closes only its own files, `src/rtl/*.sv`: `system_pkg.sv`, `system_cluster.sv`,
`system.sv`, `lanesim.sv`. Each component closes its own RTL in its own folder; here those files
are shown apart, "closed in its component", with no target, as the vendored PicoRV32 core is.

`make coverage` builds every level whose build compiles a top-level file again, with Verilator's
`--coverage-line --coverage-toggle`, in `build/cov/` (the normal builds stay without it, since
coverage slows the simulation), and runs the tests of `make regress` on each, once on `SEED`:

| Build (`build/cov/`) | Level | DUT | Tests | Data files |
|---|---|---|---|---:|
| `rows3` | Row level, the cluster's tests on real tiles | `system_cluster`, 3 tiles | `rows-regress` | 9 |
| `rows4` | The same, 4 tiles, so tile 3 is driven too | `system_cluster`, 4 tiles | `rows-regress` and `rows_count_test` (C8, 65,540 runs) | 10 |
| `design_acc2`, `design_acc3` | Design level | `system_cluster` | `design-regress` | 5 + 5 |
| `sys_acc2`, `sys_acc3` | System | `system` | The 10 sys tests; on `acc2` `sys_closure_test` with one `RUN` of 32,768 (`+LONG_RUN`) | 10 + 10 |
| `ls_acc2`, `ls_acc3`, `ls_accbug2`, `ls_mac4` | Machine | `lanesim` | The ls tests of each design, as in `ls-regress` | 12 + 6 + 2 + 4 |

[`tools/coverage.py`](../../tools/coverage.py) merges the 73 data files into one table. A line
point is one block of statements. A toggle point is one bit in one direction, so a bit has two.
A point of one file is the same point in every build that compiles it; a per-tile signal has a
point per tile, so tile 3's points come from the 4-tile builds. The top-level files have no line
points: they are continuous assignments, and a planted bug's `BUGS ? a : b` is folded to a wire
when the bit is 0, so it leaves no point to hit or to exclude. Coverage is off for the testbench
and UVM files in these builds: with a line counter inside `vif()`, Verilator 5.055 rejects
`@(posedge vif().clk)` in the cpu's testbench.

Every point is hit by a test or listed with its reason in
[`coverage_exclude.txt`](coverage_exclude.txt). `make coverage` runs `tools/coverage.py
--strict`: it fails on a point neither hit nor excluded (listed in `build/cov/holes.txt`), on an
exclusion that excludes nothing and on one that matches a hit point. So does step
`main-coverage` of `tools/run_checks.py --level full`.

Measured 2026-12-07 from a clean tree (`git clean -xfdq`), `SEED=1`, `JOBS=2`: 2,700 s (45.0
minutes) with the 10 builds, the firmware and the images; `build/cov/` 8.3 GB. Per build, `JOBS=3`
(build and tests): `rows3` 133 s, `rows4` 200 s, `design_acc2` 114 s, `design_acc3` 109 s,
`sys_acc2` 272 s, `sys_acc3` 213 s, `ls_acc2` 339 s, `ls_acc3` 252 s, `ls_accbug2` 164 s,
`ls_mac4` 395 s; 2,191 s in all. Seeds 1 to 4, each by itself from a clean tree, `JOBS=3`: the same table on
each, 2,294 s, 2,397 s, 2,425 s and 2,416 s. Seed 2 first left `value[27]` 1 to 0 unhit (a
random end value had closed it on seed 1); `ls_mirror_test` now sets `VALUE` to all ones first,
and seed 2 passed with it (`ls_acc2` run again in the same tree). The 2,700 s at `JOBS=2` were
measured before that change, which adds one store to the program. 3 of the 10 builds would do
(below): about 811 s at `JOBS=3`.

Version 2 of the software interface (`SIZES` in `lanesim`, `ls_sizes_test`), 2026-12-09,
`SEED=1`, `JOBS=2`, in a tree with the normal builds: passed in 2,290 s, `build/cov/` 8.3 GB. The
table below is the same, point for point in the totals: no line moved. `lanesim.sv` gives
`hostlink_regs` a constant `SIZES`, which adds no signal of its own; the wires that carry the new
register traffic (`bus_addr`, `bus_wdata`, `bus_rdata`, `cmd`) had every bit hit before.

| RTL file | Line hit | Line excluded | Line total | Toggle hit | Toggle excluded | Toggle total |
|---|---:|---:|---:|---:|---:|---:|
| `rtl/system_pkg.sv` | 0 | 0 | 0 | 0 | 0 | 0 |
| `rtl/system_cluster.sv` | 0 | 0 | 0 | 2,273 | 171 | 2,444 |
| `rtl/system.sv` | 0 | 0 | 0 | 860 | 32 | 892 |
| `rtl/lanesim.sv` | 0 | 0 | 0 | 738 | 8 | 746 |
| Total | 0 | 0 | 0 | 3,871 | 211 | 4,082 |

| Exclusion reason | Points | What |
|---|---:|---|
| Constant by construction | 8 | `bus_addr[1:0]` and `regs_bus_addr[1:0]` in `lanesim`: the cpu's `bus_addr` is word aligned, bits 1:0 always 0 ([cpu specification](../components/cpu/README.md), ports) |
| Forbidden by the specification | 16 | Bit 0 of each tile's first flip-flop row (`tile_cfg_ff_base`, `tiles_cfg_ff_base`, 4 tiles): `cfg_ff_base` is even ([tile specification](../components/tile/README.md), ports) |
| Counter bits a simulation cannot reach | 187 | Bits 16 to 31 of the cluster's `cycles` (31) and of every tile's `cycles` (124, 4 tiles), in `system_cluster`: `rows_count_test` takes bits 0 to 15 up and down and bit 16 up (only its fall is excluded). Bits 16 to 31 of the hostlink's `cycles` (32), in `system`: the `RUN` of 32,768 takes bits 0 to 15 up, the reset after it down. Bit N first rises after 2^N runs or simulated cycles |

Before this closure (2026-12-07, seed 1, the same 10 builds and the tests before S11, J11 and
J12; and the earlier `make coverage`, `sys` and `ls` on `acc2` only):

| RTL file | Toggle hit / total, earlier `make coverage` | Toggle hit / total, 10 builds merged | Toggle hit + excluded / total, now |
|---|---:|---:|---:|
| `rtl/system_cluster.sv` | 1,524 / 1,644 (`sys`) | 2,265 / 2,436 | 2,273 + 171 / 2,444 |
| `rtl/system.sv` | 856 / 892 (`sys`) | 856 / 892 | 860 + 32 / 892 |
| `rtl/lanesim.sv` | 672 / 746 | 672 / 746 | 738 + 8 / 746 |
| Total | 3,052 / 3,282 | 3,793 / 4,074 | 3,871 + 211 / 4,082 |

Merging the 10 builds closed the per-tile, address and opcode holes of `acc2` (more tiles, longer
programs, the row level's random programs) and the tiles' `error` (the row level's
`rows_error_test` on real tiles). What still needed a test:

| Points | Closed by |
|---|---|
| `system.sv` `cycles[15:14]` | `sys_closure_test`'s long `RUN` of 32,768 in `make coverage` (`+LONG_RUN`); 8,192 in `make regress` |
| `lanesim.sv` `bus_addr[29:14]`, `regs_bus_addr[29:14]` | `ls_mirror_test` (J12): the registers at `0x8000_0000` + 2^k |
| `lanesim.sv` `value[8]` 1 to 0, `fault` 1 to 0; on seed 2 `value[27]` 1 to 0 (random values had closed it on seed 1) | `ls_mirror_test`: `VALUE` all ones, then the sum, then a reset, so every bit of `VALUE` rises and falls whatever the seed; `ls_fault_test` twice, a reset between |
| 8 new points: `clu_tile_error[3:0]`, planted bug 9's wire | Every tile error (S11, J11, the row level) |

Only `rows4`, `sys_acc2` and `ls_acc2` hold points no other build hits (52, 4 and 93 points with
that build left out). Those three alone close every point.

## Run it

From the main directory of the repository:

```bash
make regress                                   # rows-regress, design-regress, sys-regress, ls-regress
make rows-regress                              # tiles + cluster, row level, 3 tiles
make rows-sim ROWS_TEST=rows_stall_test        # one of them
make design-regress                            # tiles + cluster, design level, acc2 and acc3
make design-sim SPLIT=2 DESIGN_TEST=acc_random_test
make sys-regress                               # through the hostlink, acc2 and acc3
make sim TEST=sys_ratio_test SPLIT=3 SEED=7    # one of them
make fw ls-images ls-regress                   # the machine: acc2, acc3, accbug2, one build each
make ls-sim LS_TEST=ls_again_test SEED=3       # one of them, on acc2
make ls-sim LS_DESIGN=acc3 LS_TEST=ls_run_test # on acc3 (3 tiles)
make mutants                                   # every planted bug of every level, one build each
make ls-mutants                                # the 10 wiring bugs against the judge of lanesim
make ls-fault-image                            # acc2's image with one exchange entry changed
make ls-design-bug                             # accbug2: 0 mismatches, code 4
make ls-one LS_DESIGN=mac4 SEED=1,2,3,4        # mac4's 3 tests on 4 seeds
make ls-long                                   # mac4's tests at full length (make check-full)
make ls-perf                                   # the machine's clocks per simulated cycle
make fault-demo SPLIT=2                        # only the changed exchange entry
make perf                                      # the measurements
make coverage                                  # line and toggle coverage of src/rtl/, every level, strict
./build/acc2/uvm/Vtb_system_top +UVM_TESTNAME=sys_random_test +PROG=build/acc2 \
  +HOST_NS=10 +CLUSTER_NS=13.7 +PHASE_NS=2.9
```

Logs go to `build/rows3/logs/`, `build/acc<SPLIT>/design-logs/`, `build/acc<SPLIT>/logs/` and
`build/ls_<LS_DESIGN>/logs/`. One build takes about 3 minutes (estimate); a `lanesim` build
172 to 190 s with `JOBS=2` (measured).

**Another `AW`.** `make <target> AW=<n>` runs any target above on tiles with `n` row address
bits, 10 to 12 (the [tile](../components/tile/README.md) takes the macro `LANESIM_AW`; default
10). Verilator and Yosys get `LANESIM_AW=<n>`, every `lsc.py` call gets `--aw <n>`, and every
output goes under `build/aw<n>/` in place of `build/` (`build/aw12/acc2/`, `build/aw12/ls_acc2/`,
`build/aw12/cov/`). The machine's tests get `+IMG_DIR=build/aw<n>`. The firmware does not depend
on `AW`: it is built once, in `build/fw/`, and the machine of every `AW` loads that file. With
`AW=10`, or without `AW`, every path and command is the one above. At `AW` 12 `make ls-regress`
also runs [`mac12x6`](#requirements-1). `make depth` takes `AW` 10 only (`tools/depth.py` takes no
macro).

```bash
make regress AW=12 SEED=2                      # the four sets on tiles of 4,096 rows
make ls-sim AW=12 LS_DESIGN=mac12x6            # mac12x6's ls_smoke_test, AW 12 only
make size-checks AW=12                         # each size check with the numbers of AW 12
```

| Knob | Default | Effect |
|---|---:|---|
| `AW=n` (`make`) | 10 | Row address bits of every tile: 10, 11 or 12. Builds under `build/aw<n>/` |
| `+CYCLES=n` | per test | Simulated cycles |
| `+HOST_NS`, `+CLUSTER_NS`, `+PHASE_NS` | 10, 10, 0 | Clock periods and the cluster clock's start, ns |
| `+STALL=p`, `+STALL_MAX=n` | 0, 8 | % chance per host clock that the host stops taking results, and the longest stop |
| `+GAP=p`, `+GAP_MAX=n` | 0, 4 | % of commands sent after a gap, and the longest gap, host clocks |
| `+RUN_MIN=n`, `+RUN_MAX=n` | 1, 1 | N of the `RUN` per simulated cycle |
| `+WATCHDOG_US=n` | 500 | If no command, result or `done` moves for this long, the test reports the link stuck and ends |
| `SEED=n` | 1 | Lane stimulus and every random choice |

The machine's tests take `+SEED=n` (the plan's seed), `+GAP=p`, `+GAP_MIN=n`, `+GAP_MAX=n` (the
stream's gaps), `+MAX_CLOCKS=n` (host clocks per run, default 400,000), `+HOST_NS`, `+CLUSTER_NS`,
`+PHASE_NS` (default 10, 7.3, 1.1), `+FW=file`, `+IMG_DIR=dir`, `+SETTLE=n` (cluster clocks
before the cycle monitor reads rows, default 3), `+MAX_MSGS=n` (mismatch messages printed per
check, default 10; every mismatch is counted) and `+STEPS=n` (steps of `ls_run_test` and
`ls_long_test`, default 64 and 12; `make ls-regress` gives `mac4` 16 and 3) and
`+ERR_FIRST_TILE=n` (the first tile `ls_tile_error_test` makes bad, default 0; `mac4` 3 in `make
ls-regress`). `sys_closure_test` takes `+LONG_RUN=n` (its long `RUN`, default 8,192).

`tools/regress.py` reads `cycles` as compared simulated cycles, and `mismatches` as wrong design
bits plus wrong, lost or extra link results; for the machine, as K0 to K5 together.

## Status

| Date | Code | Result |
|---|---|---|
| 2026-12-05 | First RTL and testbench | 9 of 9 tests passed on `acc2` and `acc3` (`make regress`, seeds 1 and 2, clean build), 0 mismatches, 0 assertion errors. `sys_closure_test` at 100% on both. 3 of 3 planted wiring bugs caught by all 3 tests (`make mutants`). `make lint` clean. Measurements: [../rtl/README.md](../rtl/README.md#numbers) |
| 2026-12-05 | Moved to the main directory (`rtl/`, `uvm/`, `Makefile`); `LANES` parameter removed | Clean tree (`git clean -xfdq`). 9 of 9 tests passed on `acc2` and `acc3` (`make regress`, seeds 1 and 2), 0 mismatches, 0 assertion errors, `sys_closure_test` at 100% on both. 3 of 3 planted wiring bugs caught by all 3 tests (`make mutants`, same mismatch counts as above). `make perf`: 75.0, 78.0, 83.0, 87.0; inside a `RUN` of 100: 53.99 and 61.99, unchanged. `make fmax`: `cluster_clk` 149.19 / 150.67 MHz, 6,629 LUT4, 4,764 FF, unchanged. `make lint` clean here and in `src/components/tile/`, `src/components/cluster/`, `src/components/hostlink/`. `tools/check_repo.py` 0 problems. `src/components/hostlink/`: 11 of 11 (`make regress`) |
| 2026-12-05 | Tiles taken out of the cluster: `system_cluster` wires them; the cluster's row-level tests reused here on real tiles, its design-level tests moved here; `system_cluster_sva`; 2 more planted bugs | `make regress`, seed 1: row level 9 of 9 on 3 tiles, closure 100.0% (104 runs); design level 5 of 5 on `acc2` and `acc3`, 64/64 lanes; sys 9 of 9 on `acc2` and `acc3`, closure 100.0%; 0 mismatches, 0 assertion errors. `make mutants`: 5 of 5 planted bugs caught by 3 of 3 tests each, and the changed exchange entry on both splits. `make perf`: direct 92 and 100; hostlink 75.0, 78.0, 83.0, 87.0; inside a `RUN` of 100: 53.99 and 61.99, unchanged. `make fmax`: `system` `cluster_clk` 146.0 / 148.8 MHz, `system_cluster` 153.8 / 161.9 MHz. `make depth`: 10 gates |
| 2026-12-05 | Row level: the cluster's tests with `a_tile_error_seen` and 2 counted cover points; `rows_random_test` starts every other set's runs right after the inputs | Clean tree (`git clean -xfdq`). `make rows-regress`, seed 1: 9 of 9 on 3 real tiles, 0 mismatches, 0 assertion errors, closure 100.0% (108 runs), cover hits 30 and 3. Design level and sys level not rerun: their code did not change |
| 2026-12-05 | Row level: `c_tile_error_at_done` counted, required only with the tile responder; directed tile-error clocks in `rows_error_test` (responder only) | Clean tree (`git clean -xfdq`). `make rows-regress`, seed 1: 9 of 9 on 3 real tiles, 0 mismatches, 0 assertion errors, closure 100.0% (108 runs); cover hits: `c_tile_access_before_start` 30, `c_tile_error_in_run` 3, `c_tile_error_at_done` 0. `make mutant-sc` for bits 3 and 4, seed 1: caught by 3 of 3 tests each, numbers in the table above. Bits 0 to 2 and `make fault-demo` not rerun: they do not use `rows_random_test` |
| 2026-12-06 | `lanesim` and its pin-level tests (`lanesim/`), firmware (`src/fw/`), images from the compiler | `make ls-regress`, seeds 1 and 2: 5 of 5 on 2 tiles, every end as expected, 0 assertion errors. `make ls-sim LS_TILES=3`: `ls_smoke_test` passes on 3 tiles with `acc3`, `value` `e19949f2`, the same as `acc2` on 2 tiles. `make ls-mutants`: 4 of 4 planted bugs caught, by 5, 5, 2 and 5 tests. Question 1 is not yet answered at this level; the machine is checked only by its own pins |
| 2026-12-06 | Stage 2: the judge. Reference agent with `REF_COPIES` fresh Verilator copies, plan model, cycle monitor, scoreboard K0 to K5, coverage, `lanesim_sva`, 10 tests and `ls_perf_test`; compiler gives flip-flops and mailboxes by name | Clean tree (`git clean -xfdq`). `make check JOBS=2`: 14 of 14 steps pass, 2,440 s; compiler 599 passed, 5 skipped. `make ls-regress`, seeds 1 and 2: `acc2` 9 of 9, `acc3` 4 of 4, `accbug2` 2 of 2, 0 mismatches, 0 assertion errors, closure 100.0% on `acc2` and `accbug2`. `ls_smoke_test` `value` `e19949f2` on `acc2` and `acc3`. `make mutants`: 9 of 9 wiring bugs caught on `lanesim` by every test run (7, or 2 for bit 7), the changed image by 2 of 2, `accbug2` 0 mismatches and code 4. `make perf`: 3,542.00 and 3,550.00 cluster clocks per simulated cycle, 53.99 and 61.99 inside a `RUN` of 100. No mismatch on the unchanged machine |
| 2026-12-06 | Coverage as SystemVerilog covergroups (`cg_bug` only on `accbug2`, `cg_mailbox` only with mailboxes); the scoreboard counts the words taken for `ls_reset_test`, the coverage steers nothing | Clean tree (`git clean -xfdq`). `make ls-regress JOBS=2`, seeds 1 and 2: `acc2` 9 of 9, `acc3` 4 of 4, `accbug2` 2 of 2, 0 mismatches, 0 assertion errors, 0 `UVM_ERROR` in 30 logs, closure 100.0% on `acc2` and `accbug2`. Coverage per test unchanged on `acc2` and `acc3`; `ls_design_bug_test` 54.0% to 57.3% (seed 1) and 57.6% to 60.4% (seed 2), as the mean on `accbug2` is now over 8 groups. `make mutant-ls MUT_MASK=000000010`: 7 of 7 tests caught, every per-check count as before. `make lint` clean. `tools/check_repo.py` 0 problems. Not rerun: `acc3` and `accbug2` with a planted bug, `make perf` |
| 2026-12-06 | Planted problems on 8 seeds | `make mutants SEED=1,2,3,4,5,6,7,8`: 616 runs with a planted problem, every one caught by its test (bits 0 to 4 at the levels below the machine 120, changed exchange entries 16, the 9 bits on the machine 464, the changed image 16); `ls_design_bug_test` 8 of 8 with 0 mismatches and the design's check |
| 2026-12-07 | `mac4`: `mac12` over 4 tiles on the machine (`--tile-rows 570`), J1 to J3 on it, `+STEPS`, `make ls-long`, bits 0, 3 and 4 planted on it | Clean tree (`git clean -xfdq`), `JOBS=3`. `make ls-one LS_DESIGN=mac4 SEED=1,2,3,4`: 12 of 12, `make ls-long SEED=1,2,3,4`: 12 of 12, 0 mismatches, 0 assertion errors. `make mutant-ls LS_DESIGN=mac4`, seeds 1 to 4: bits 0, 3, 4 each caught by 12 of 12 runs (bit 4 by K0 alone). `tools/run_checks.py --level default`: seed 1 14 of 14 in 2,276 s, `main-regress` 1,568 s (1,492 s before `mac4`, same tree, same day); seed 2 14 of 14 in 2,363 s, `main-regress` 1,601 s. In `main-regress` `mac4` took 113.5 s of tests (seed 1) and its build 146 s. The 52 other tests of `main-regress`, seed 1: the same cycles, lanes, mismatches and coverage as before. `--level quick` 8 of 8, 47 s. `make ls-perf LS_DESIGN=mac4`: 20,588.00 and 500.99 |
| 2026-12-07 | Top-level code coverage closed (`make coverage`: 10 builds merged, strict, `coverage_exclude.txt`); S11 `sys_tile_error_test`, J11 `ls_tile_error_test`, J12 `ls_mirror_test`; `ls_fault_test` twice; planted bug 9 (tile 0's `error` low); `tools/coverage.py --component` | Each from a clean tree (`git clean -xfdq`), `JOBS=3` unless named. `make coverage`: seeds 1, 2, 3, 4 each by itself, every point hit or excluded (table in [Code coverage](#code-coverage)); seed 1 at `JOBS=2` 2,700 s. `make regress SEED=1,2,3,4`: 244 of 244 runs passed (61 tests), 0 mismatches. `make mutants`, seed 1, in its parts: 92 of 92 runs caught; bit 9 on seeds 1 to 8: `sys_tile_error_test` 8 of 8, `ls_tile_error_test` 8 of 8. `tools/run_checks.py --level default`, step by step: seed 1 14 of 14, `main-regress` 2,032 s (main before this work, same machine, same day: `make regress` 1,893 s; tests 608.0 s before, 755.7 s after, so the new and changed tests add 148 s); seed 2 14 of 14, `main-regress` 2,066 s. `--level quick` 8 of 8, 56 s. The cluster's `make coverage` still passes (seed 1, 424 s). `make lint` clean. `tools/check_repo.py` 0 problems |
| 2026-12-08 | Review of the row above. `ls_mirror_test` stores the inverted words to `CMD0` and `CMD1` before its `READ`, so its result must come from the tile: bit 6 now makes it fail. `cg_outputs` samples a value as wide as the outputs need: about 8 s less at the start of every machine test, the same coverage | Each from a clean tree (`git clean -xfdq`), `JOBS=2`, two sets at once. `make coverage` on seeds 1, 2, 3, 4, each by itself: every point hit or excluded, the same table (3,871 hit, 211 excluded of 4,082 toggle points). `tools/run_checks.py --level default`: 14 of 14 on seed 1 and on seed 2. The four regress sets on seeds 3 and 4: 122 of 122 runs passed. `make mutants`, seed 1, in its parts: 93 of 93 runs caught (bit 6 with 8 tests). Bit 6 on seeds 1 to 8: `ls_mirror_test` 8 of 8, K4 2 of 2 each. Bit 9 on seeds 1 to 8: `sys_tile_error_test` 8 of 8, `ls_tile_error_test` 8 of 8. `make ls-long`, seed 1: 4 of 4. The cluster's `make coverage` passes (seed 1). `--level quick` 8 of 8. `tools/check_repo.py` 0 problems. The machine tests' times in [Measurements](#measurements-1) are from this state |
| 2026-12-09 | Version 2 of the software interface at the top level (sizes proposal, step 2): `SIZES` in `lanesim`, copy entries in their load word at the design and system levels, version 2 images in the machine's testbench, the bus monitor, K0's `SIZES` check, K1's "nothing sent before a refusal", K4's accept rule, J13 `ls_sizes_test`, `cg_sizes` | `JOBS=2`, one make at a time. `make rows-regress`, `design-regress`, `sys-regress`, `ls-regress`, seeds 1 and 2: 9, 10, 20 and 24 of 24 passed each, 0 mismatches. Against `main` (version 1) at seed 1, the same machine: the same tests, simulated cycles, lanes and checked items, except: the row level's coverage per test (the cluster's 10th group, `cg_xchg_word`, from the cluster's own step); the machine's coverage per test (8 groups in place of 7: `cg_sizes`); K0 one more item per `SIZES` load, K4 one more per end (the accept rule), K1 one more per run refused by its mark or sizes word; `ls_image_test`'s other tile count now ends with code 1, detail 2 before any command (was code 3, step 1); host clocks per run 2 to 6 % fewer (`acc2` smoke 50,344 in place of 52,432). `make mutant-sys MUT_MASK=0000000010`, `mutant-sc MUT_MASK=0000001000`, `mutant-ls MUT_MASK=0001000000`, `ls-fault-image`, `ls-design-bug`, seed 1: all caught. `make coverage`, seed 1: closed, the same table. `make lint` clean, `make size-checks` 11 of 11 stop, `make synth` 4,608 LUTs. `tools/run_checks.py --level quick` 9 of 9. Compiler pytest 618 passed, 5 skipped. `tools/check_repo.py` 0 problems. Not run: `make mutants` in full, `make ls-long`, `make fmax`, `make depth`, seeds 3 and 4 |
| 2026-12-09 | The same code, checked from a clean tree before the merge (branch `feature/sizes-step2` with `main` merged in) | `JOBS=2`. `tools/run_checks.py --level default`, seeds 1 and 2: 15 of 15 steps passed each. `make ls-long`, seed 1: 4 of 4 passed, 0 mismatches. `make coverage`, seed 1: closed, 73 data files, 3,871 points hit and 211 excluded of 4,082, the table of before. Every planted bug, seed 1, one build each: `make mutant-sys` for bits 0, 1, 2 and 9, `make mutant-sc` for bits 3 and 4, `make fault-demo` on 2 and 3 tiles, `make mutant-ls` for the 10 bits on `acc2` and for bits 0, 3 and 4 on `mac4`, `make ls-fault-image`, `make ls-design-bug`: every listed test caught its problem ([results](#planted-problems-results)). `make ls-perf` on `acc2` and `mac4`: 3,430 and 19,804 cluster clocks per simulated cycle. `make synth`: `lanesim` 4,608 LUTs, 4,438 flip-flops. The compiler's outputs against `main`: 87 of 91 files byte-identical, the 4 `image.hex` differ. Not run: `make fmax`, `make depth`, seeds 3 and 4 |
| 2026-12-09 | `AW` as a build choice at the top level (sizes proposal, step 3): `make AW=<n>` (10 to 12, `build/aw<n>/`), the file readers in whole bytes of `IW` and `XW`, the scratch rows from `ROWS / 2`, `mac12x6` at `AW` 12, size checks that follow `AW` | `JOBS=2`, one make at a time. `AW` 10 against commit 3d27e25: `make regress`, seeds 1 and 2, every per-test line the same (the time column aside); `make synth` the same (4,608 LUTs, 4,438 flip-flops); the compiler's 91 output files byte-identical; `make coverage`, seed 1: 3,871 hit and 211 excluded of 4,082, as before; the firmware's sha256 the same. `AW` 12: `make regress`, seeds 1 and 2, 66 of 66 each (`mac12x6`'s 3 included), 0 mismatches, closure tests at 100.0 %. `AW` 11: `make regress SEED=1`, 63 of 63, 0 mismatches, closures at 100.0 %. At 11 and 12 the shared tests differ from `AW` 10 in coverage per test only ([results](#at-another-aw)). `make mutant-sys MUT_MASK=0000000010`, `mutant-sc MUT_MASK=0000001000`, `mutant-ls MUT_MASK=0001000000`, `ls-fault-image`, `ls-design-bug`, seed 1, at `AW` 10 and 12: all caught. `make size-checks` at 10, 11 and 12: 13 of 13 stop. `tools/run_checks.py --level quick`: 9 of 9 at `AW` 10; 5 pass and 4 skipped at `AW` 12. `make synth` at 10, 11 and 12, `make fmax-lanesim` at 10 and 12: [../rtl/README.md](../rtl/README.md#numbers). `tools/check_repo.py` 0 problems. Not run: `make mutants` in full, `make ls-long`, `make coverage` at 11 and 12, seeds 3 and up |
| 2026-12-09 | The same code, checked from clean trees before the merge (branch `feature/sizes-step3` at b044a00) | `JOBS=2`, two sets at once. `AW` 10: `tools/run_checks.py --level default`, seeds 1 and 2: 15 of 15 steps each; the 63 lines of `make regress`, seed 1, are those of before (the time column aside). `make ls-long`: 4 of 4. `make coverage`, seed 1: closed, 73 data files, 3,871 points hit and 211 excluded of 4,082. The 23 planted-problem targets, seed 1: all caught, every line that of step 2's check. `make ls-perf` on `acc2` and `mac4`: 3,430 and 19,804. `make synth`: 4,608 LUTs, 4,438 flip-flops. The compiler's 91 output files byte-identical to step 2's. `AW` 12: `make rows-regress`, `design-regress`, `sys-regress`, `ls-regress`, seeds 1 and 2: 9, 10, 20 and 27 of 27 each, 0 mismatches, closure tests at 100.0 %; `make ls-long`: 4 of 4; the 23 planted-problem targets, seed 1: all caught ([results](#at-another-aw)); `make ls-perf LS_DESIGN=mac12x6`: 59,648 and 2,660.99. `AW` 11: the four sets, seed 1: 9, 10, 20 and 24 of 24. `tools/run_checks.py --level quick` at 10, 11 and 12: 9 of 9; 5 pass and 4 skipped; the same. `make synth` and `make fmax-lanesim` at 10, 11 and 12: [../rtl/README.md](../rtl/README.md#numbers). Not run: `make coverage` at 11 and 12 (the tile's own is closed at 12), `make depth`, seeds 3 and up |

The hostlink's cluster monitor cleared its `READ`s in flight only on a clock edge with `rst_n`
low. A pulse of half a cluster clock falls between two edges. It still resets the real cluster
(the reset is asynchronous), so the monitor expected answers that never came: 15 errors in
`sys_reset_test`. It now also clears after any fall of `rst_n`, as the hostlink's cluster model
already did. The hostlink's own tests use such short pulses only with the cluster on its own
reset, so their results do not change.

Not run: a real soft CPU as the controller at the `system` level (`lanesim` has one); timing of the paths between the two clocks (no
constraints written).

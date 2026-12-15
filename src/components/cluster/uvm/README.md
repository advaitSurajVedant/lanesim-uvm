# cluster test plan

**What the cluster must do, which test shows it, and what decides pass or fail.** All testing is
UVM. The specification is [../README.md](../README.md).

These tests run the cluster alone: control and exchange, no tiles. A tile responder plays every
tile on the cluster's tile side. The cluster with real tiles is tested at the
[top level](../../../uvm/README.md), with this same environment.

## How correctness is decided

| What runs | Compared with | Why that is trusted |
|---|---|---|
| Random programs for every tile and a random exchange table, loaded, run and read back through the host side | A model: one instruction-set model per tile, the same one the [tile](../../tile/uvm/README.md) is checked against, plus the copy of every exchange entry | The tile model is already proven against the tile. The copy is one assignment per entry |
| Every program word and first flip-flop row that reaches a tile's port, watched by the tile monitor | The load port: a `LOAD_PROG` for that tile in the same clock, with its address and word; a `LOAD_FF_BASE` for that tile with a new value, in the clock after it. Nothing else may reach a tile, and a first flip-flop row goes to 0 only in a reset | The rule is the [load timing](../README.md#loading) of the specification. It also checks words a run never uses, such as a word overwritten before the run. Counted as `tile loads` in the scoreboard's report and in its `by check, wrong of compared` line; a wrong one is a mismatch |

The tile responder answers the tile side as [tile/README.md](../../tile/README.md) specifies a
tile. It uses its own `isa_model` per tile, separate from the scoreboard's. A row read back by
the host has gone through the cluster twice: out of the tile side to the responder, and back.

Assertions (`sva/cluster_sva.sv`) are bound into the cluster and run in every test. They check
the host side and every rule a tile puts on its inputs.

![Row-level environment](../docs/img/tb.svg)

## Requirements

| # | The cluster must | Test | Coverage | Checked by |
|---|---|---|---|---|
| C1 | Load a program word, a first flip-flop row, an exchange entry and the table length into the right place. Take an exchange entry from its load word at the positions of `cluster_pkg` (`XL_*`), using only the low `RW` and `TW` bits of each field | Every test loads through the port; every entry in the load word's form (the item holds the fields, the driver packs the word, the monitor unpacks it). Every entry at an odd table address has every bit above the used ones set. `rows_random_test`: every set first loads a program word of all ones and one of all zeros at address 0 of each tile, which its program overwrites; the odd sets take every tile's first flip-flop row at random, even, from 16 to 1,006, bits 2:0 stepping 0, 2, 4, 6 | `cg_load`: kind x tile, and a bad tile. `cg_xchg_word`: an entry word with the bits above the used ones clear and set | Scoreboard: every row read back after the run; every word and first flip-flop row on the tile side against the load port (tile loads) |
| C2 | Write and read a row of the named tile, `HOST_RD_LAT` = 5 clocks from `row_re` to `row_rvalid` | `rows_host_test`: every row of every tile, tiles taking turns clock by clock | `cg_row`: tile x write or read | Scoreboard, `a_read_latency`, `a_rvalid_has_a_cause` |
| C3 | Start every tile on the same clock and wait for all of them | `rows_length_test`: each tile in turn ends last, then all equal | `cg_end`: which tile ends last; equal lengths | `a_tiles_start_together`, `a_wait_for_all_tiles`, `a_tile_start_idle` |
| C4 | Copy every exchange entry, in order, after the run | `rows_xchg_test`: 0, 1, 300, 700 and `XCHG_DEPTH` entries (1,024 at `AW` 10). `rows_random_test`: 0 to 200 | `cg_table`: 5 length bins. `cg_entry`: source x destination tile | Scoreboard |
| C5 | Stall the exchange when its next read is for the tile a write reaches in that clock | `rows_stall_test`: tables that turn round between two tiles every 1 to `XCHG_LAG` + 1 = 6 entries | `cg_stall`, `cg_burst`: 1 to `XCHG_LAG` = 5 stalls in a row | Scoreboard (run length), `a_tile_one_access` |
| C6 | Keep `busy` high for L + 9 + X + S + 7 clocks and pulse `done` once | Every test | `cg_run`: 1-40, 41-200, 201 to `XCHG_DEPTH` - 1, `XCHG_DEPTH` and more clocks (201-1,023 and 1,024+ at `AW` 10; a full table alone takes `XCHG_DEPTH` clocks) | Scoreboard, `a_run_length`, `a_done_is_one_pulse`, `a_done_means_idle` |
| C7 | Set `error` for a tile error, and for a tile at or above `TILES` in a load, a row access or an exchange entry, and for a table length above `XCHG_DEPTH`. For a tile error, in the clock after `tile_error` rises, also in the middle of a run | `rows_error_test`: each cause after a reset; a tile error on every tile in turn (3 times with 3 tiles), rising 2 clocks after `tile_start`, at a random clock, and in the clock of `tile_done` | `cg_error`: 5 causes. Counted: `c_tile_error_in_run` (`tile_error` rises before the clock of the tile's `tile_done`) and `c_tile_error_at_done` (in that clock) | Scoreboard, `a_error_sticky`, `a_tile_error_seen` |
| C8 | Count finished runs in `cycles` | Every test. `rows_count_test`: 65,540 runs back to back, so `cycles` passes 2^16 | | Scoreboard, `a_cycles_count_runs` |
| C10 | Reach 100% of the coverage model | `rows_closure_test`: every sequence in one run | All 10 covergroups, and the 3 counted cover points of `cluster_sva` | The test fails below 100%, or if a counted cover point has 0 hits. `c_tile_error_at_done` is required only with the responder |
| C11 | Answer a row read of a tile at or above `TILES` with 0 after 5 clocks and set `error`; ignore a row write there | `rows_missing_test`: 3 runs, each followed by reads and writes of missing tiles between reads of real tiles, clock by clock | `cg_row`: the bad tile x write or read | Scoreboard, `a_missing_tile_reads_0`, `a_read_latency` |
| C12 | Keep every rule of a tile's inputs on the tile side | Every test. `rows_random_test` starts every other set's runs in the clock after the last input write | `c_tile_access_before_start` (counted): a row access in the clock before `tile_start` | `a_tile_*` (below); the responder reports each break as an error |

C9, running a design split by the compiler, needs real tiles. It is tested at the
[top level](../../../uvm/README.md) (`make design-regress`).

**Counted cover points.** The regress table shows no SVA cover counts, so `cluster_sva` counts
the hits of each cover point this plan lists and puts the count in `uvm_config_db`. Every test
prints them (`SVA_COVERS` in its log). `rows_closure_test` fails if one is 0. With real tiles
(`tile_responder` = 0) the tile chooses the clock of its error, so there `c_tile_error_at_done`
is not required. The other cover
points of `cluster_sva` (`c_stall`, `c_long_stall`, `c_host_read`) are not counted and not
listed: `cg_stall`, `cg_burst` and `cg_row` count the same events.

A row access in the clock of a tile's `tile_done` is allowed by the tile but cannot happen on a
correct cluster, so it has no cover point. In that clock `busy` is high, so the host cannot
reach the tile. The exchange cannot either: `cluster_ctrl` sets `ctrl_xchg_run` one clock after
the last `tile_done`, and the exchange reads only after that. Measured on 2026-12-05: 0 hits in
all 9 tests, 3 tiles, seed 1. Only a cluster with the planted bug `5'b00100` could make one.

## Environment (`rows/`)

| Class | File | Job |
|---|---|---|
| `cluster_item` | `rows/agent/cluster_item.sv` | One host operation: loads, row writes, row reads, a run or a reset |
| `cluster_driver` | `rows/agent/cluster_driver.sv` | Drives `cluster_if`. Reads are pipelined, one `row_re` per clock. A row write item with `then_run` pulses `start` in the clock after its last write |
| `cluster_monitor` | `rows/agent/cluster_monitor.sv` | Passive. Reports every load, row write, row read, run (with its `busy` clocks) and reset |
| `cluster_tile_responder` | `rows/agent/cluster_tile_responder.sv` | Plays `TILES` tiles on `cluster_tile_if`, below |
| `cluster_tile_monitor` | `rows/agent/cluster_tile_monitor.sv` | Passive, on `cluster_tile_if`. Reports every program word a tile takes and every change of a tile's first flip-flop row, with its clock |
| `cluster_tile_agent` | `rows/agent/cluster_tile_agent.sv` | Holds the responder and the tile monitor. Built when `cluster_agent_cfg.tile_responder` = 1, the default |
| `rows_model` | `rows/env/rows_model.sv` | One `isa_model` per tile (compiled in from the tile), the first flip-flop rows, the table, `error`, `cycles` |
| `rows_scoreboard` | `rows/env/rows_scoreboard.sv` | Replays what the monitor saw on the model. Checks every row read, `error`, `cycles` and the run length; with the tile monitor, every load word and first flip-flop row that reaches a tile |
| `rows_coverage` | `rows/env/rows_coverage.sv` | 10 covergroups, fed by the scoreboard |
| `rows_set` | `rows/seq/rows_set.sv` | One random program per tile (from the tile's `isa_gen_pkg`) and a table that keeps both table rules |
| 9 virtual sequences | `rows/seq/rows_*_vseq.sv` | One per test |

The tile's `isa_gen_pkg`, `isa_model` and `isa_skip_name_check` are compiled in from
`../../tile/uvm/isa/`, not copied.

**Reuse at the top level.** `src/uvm/system_cluster/tb_system_cluster_rows_top.sv` compiles this
environment unchanged on `system_cluster`, the cluster wired to real tiles. Only the top module
is new. It sets `tile_responder` = 0, so the real tiles answer.

## Tile responder

Clock edge e is the edge that samples the cluster's outputs of clock e.

| Tile side input | The responder |
|---|---|
| `tile_prog_we[k]` | Stores `tile_prog_wdata` at `tile_prog_addr` in tile k's program |
| `tile_row_we[k]` | The row lands at edge e + 2. Its physical row comes from the row field, the first flip-flop row of clock e, and the bank |
| `tile_row_re[k]` | The row is taken at edge e + 2 the same way, and is on `tile_row_rdata[k]` at edge e + `ROW_RD_LAT` (4). In every other clock `tile_row_rdata[k]` is random |
| `tile_start` | Every tile runs its program with its first flip-flop row of clock e, N instructions. Busy in clocks e + 1 to e + N + 9; `tile_done[k]` high in clock e + N + 10 only |
| (the run) | If the model ends the run with its error set, and it was not set before, `tile_error[k]` rises in clock e + `tile_error_offset` (`cluster_agent_cfg`, 1 to N + 10), or with -1, the default, in a random clock from e + 1 to e + N + 10, both included. It stays high until reset |
| `rst_n` low | Clears busy, done, error, the bank and the accesses in flight. Programs and rows stay |

It reports a rule break when a tile is written, read or loaded while busy, gets `tile_start`
while busy, gets a row write and a row read in one clock, or sees its first flip-flop row change
from the clock before `tile_start` to its last busy clock.

| Where it differs from a real tile | Effect on the tests |
|---|---|
| The whole program runs at edge e + 3, in the model, not one instruction per clock | None: the cluster cannot reach a tile's rows while it runs |
| `tile_error` rises in a random clock of the run. A real tile raises it in the clock of the faulty instruction | None: the cluster takes `tile_error` in any clock. To place it, the responder runs the program a second time at edge e, in a second `isa_model` per tile: N and the error depend only on the program, the first flip-flop row and the bank. The run at e + 3 must agree, or the test stops |
| `tile_row_rdata` is random outside the answer clock. A real tile shows what its bank memory last gave out | Stricter: a row taken in the wrong clock is wrong |
| No `busy`, `row_rvalid` or `cycles` | The cluster does not use them. `system_cluster_sva` checks them at the top level |
| No `tile_sva` | `cluster_sva` checks the same input rules on the cluster's ports |

Every bin of the coverage model is reached with the responder: `rows_closure_test` reaches
100.0% with 2 and with 3 tiles. No bin needs real tiles.

## Assertions (`sva/cluster_sva.sv`)

| Assertion | Rule |
|---|---|
| `a_start_only_when_idle`, `a_no_host_access_while_busy` | The host protocol |
| `a_read_latency`, `a_rvalid_has_a_cause` | A row read is answered after `HOST_RD_LAT` = 5 clocks, and only then, for any tile number |
| `a_missing_tile_reads_0` | A row read of a tile at or above `TILES` is answered with 0 |
| `a_done_is_one_pulse`, `a_done_means_idle`, `a_cycles_count_runs` | The end of a run |
| `a_error_sticky` | `error` stays high until reset |
| `a_tiles_start_together` | `tile_start` in the clock after `start`, and only then |
| `a_wait_for_all_tiles` | No exchange read before every tile has sent `tile_done`. Ends are tracked here, not taken from `cluster_ctrl` |
| `a_run_length` | `busy` lasts L + X + S + 9 + 7 clocks. L comes from `tile_start` to each `tile_done`, X from the load port; S counts `xchg_stall` |
| `a_tile_error_seen` | A tile's `tile_error` high means `error` high in the next clock. `cluster_ctrl` registers the OR of every `tile_error` into `error` |
| `c_stall`, `c_long_stall`, `c_host_read` | Cover points, not counted |
| `c_tile_error_in_run` | Cover point, counted: a tile's `tile_error` rises while the tile is busy, before the clock of its `tile_done` |
| `c_tile_error_at_done` | Cover point, counted: a tile's `tile_error` rises in the clock of its `tile_done` |

The tile input rules. A tile counts as busy from the clock after `tile_start` to the clock
before its `tile_done`, as its `busy` output would.

| Assertion | Rule on the tile side | The tile's rule ([tile/README.md](../../tile/README.md)) |
|---|---|---|
| `a_tile_one_access` | No `tile_row_we[k]` and `tile_row_re[k]` in one clock | One row access per clock |
| `a_tile_quiet_while_busy` | No row access and no `tile_prog_we[k]` while tile k is busy. The clock before `tile_start` and the clock of `tile_done` are allowed | No access and no program write while busy |
| `a_tile_ff_base_steady` | `tile_cfg_ff_base[k]` the same from the clock before `tile_start` to the last busy clock | `cfg_ff_base` steady over a run |
| `a_tile_ff_base_even` | `tile_cfg_ff_base[k]` even | `cfg_ff_base` even |
| `a_tile_start_idle` | No `tile_start` while a tile is busy | `start` only while idle |
| `c_tile_access_before_start` | Cover point, counted: a row access in the clock before `tile_start` | The host may access a row in the clock before `start` |

## Results

All on 2026-12-08, seed 1, the cluster alone with the responder. `cycles` is runs. Every test:
0 mismatches, 0 assertion errors, 0 responder rule breaks.

| Test | 2 tiles: runs, coverage | 3 tiles: runs, coverage |
|---|---|---|
| `rows_smoke_test` | 3, 46.7% | 3, 43.2% |
| `rows_random_test` | 60, 76.6% | 60, 73.2% |
| `rows_host_test` | 3, 26.7% | 3, 27.8% |
| `rows_length_test` | 6, 66.1% | 8, 62.2% |
| `rows_xchg_test` | 10, 78.6% | 10, 79.7% |
| `rows_stall_test` | 12, 65.4% | 12, 67.1% |
| `rows_error_test` | 11, 77.5% | 11, 75.5% |
| `rows_missing_test` | 3, 58.3% | 3, 53.1% |
| `rows_count_test` | 65,540, 26.7% | 65,540, 27.8% |
| `rows_closure_test` | 108, **100.0%** | 110, **100.0%** |

`make regress TILES=2` and `make regress`. Coverage is per test; only the closure test must
reach 100%. The runs are those before the entry word (head `f136249`, 3 tiles, seed 1, the same
command); the coverage of each test moved by 10 covergroups instead of 9 (before, 3 tiles:
36.9%, 70.2%, 30.9%, 58.0%, 77.4%, 63.4%, 72.8%, 47.9%, 30.9%, 100.0%).

Counted cover points in `rows_closure_test` (the `SVA_COVERS` line of its log):

| Cover point | 2 tiles, seed 1 | 3 tiles, seed 1 | 3 tiles, seed 2 |
|---|---:|---:|---:|
| `c_tile_access_before_start` | 30 | 30 | 30 |
| `c_tile_error_in_run` | 2 | 2 | 2 |
| `c_tile_error_at_done` | 1 | 1 | 1 |

30 is 10 sets of `rows_random_test` started right after their inputs, 3 runs each. The 3 tile
errors of `rows_error_test` give the other two. One is fixed 2 clocks after `tile_start` and
one in the clock of `tile_done`, so each of the two cover points has at least 1 hit on every
seed. The third is random; here it fell before `tile_done`. In `rows_error_test` alone, seed 1,
it fell in the clock of `tile_done`: 1 and 2.

With 1 tile, measured 2026-12-05 on the 9 tests of then (before `rows_count_test`), 7 passed.
`rows_xchg_test` and `rows_closure_test` stopped: their tables of 300 and 1,024 entries do not
fit the rows of 1 tile ("only 150 of 300 table entries fit the rows"). This is a limit of the test, not of the cluster.

## Do the tests fail when they should?

Each planted RTL bug is one bit of the `BUGS` parameter (`rtl/cluster_pkg.sv`), off by default.
`make mutants` builds the cluster with one bit set at a time, with 3 tiles and the responder.
Bits 0 to 3 run `rows_random_test`, `rows_stall_test` and `rows_length_test`; each must report
row mismatches. Bit 4 needs tile errors, which random programs never raise. It runs
`rows_error_test` and `rows_closure_test`; each must report 0 mismatches and an assertion
error (`regress.py --expect-bug`). Results of 2026-12-05, seed 1. On seeds 1 to 8
(`make mutants SEED=1,2,3,4,5,6,7,8`, 2026-12-06) every bug was caught by each of its tests on
all 8 seeds. After the entry word (2026-12-08, seed 1): 5 of 5 caught, 14 of 14 runs.

| Planted problem | `BUGS` | Row mismatches: random, stall, length | What else fires, in `rows_random_test` | Result |
|---|---|---|---|---|
| The exchange skips its last entry | `5'b00001` | 102, 24, 21 | `a_run_length` 51 | Caught by all 3 tests |
| The stall is switched off | `5'b00010` | 1,905, 483, 79 | `a_tile_one_access` 1,614; 1,614 responder rule breaks | Caught by all 3 tests |
| The exchange starts when the first tile ends, not the last | `5'b00100` | 1,999, 600, 127 | `a_tile_quiet_while_busy` 2,211, `a_wait_for_all_tiles` 2,190, `a_run_length` 60; 2,211 responder rule breaks | Caught by all 3 tests |
| The holding register takes the next table entry on a stall | `5'b01000` | 1,163, 182, 42 | None: only the scoreboard sees it | Caught by all 3 tests |

| Planted problem | `BUGS` | Row mismatches: error, closure | What fires | Result |
|---|---|---|---|---|
| A tile's `tile_error` is taken only in the clock of its `tile_done` | `5'b10000` | 0, 0 | `a_tile_error_seen` 11 and 18 times; 0 responder rule breaks | Caught by both tests, by the assertion only |

With bit 4 the cluster's `error` still rises before `done`, so the run's `error` that the
scoreboard checks is right. An error that rises 2 clocks after `tile_start` fails
`a_tile_error_seen` in each of the 11 clocks to `tile_done`. An error that rises in the
clock of `tile_done` is not affected.

`rows_random_test` changed on 2026-12-05 (runs started right after the inputs), so its numbers
differ from earlier rows of the Status table.

A changed exchange entry of a split design is shown at the top level (`make fault-demo`).

No planted bug corrupts a load, so the tile-load check was tried once by hand (2026-12-06, not
committed): the testbench flipped bit 40 of every all-ones program word on its way to the tile.
`rows_random_test`, seed 1, failed with `tile loads 60/2612` wrong of compared, one `LOAD` error per
fill word (`tile 0 address 0 7fffffffeffffffffff at clock 6; the load port gave tile 0 address 0
7ffffffffffffffffff at clock 6`), and 0 rows, status or timing wrong: only this check sees it,
since the run never uses the overwritten word.

## Measurements

| Number | Value | Run | Source |
|---|---|---|---|
| LUTs, flip-flops, block RAM, `TILES` = 2 | 292 (+ 23 SRL), 269, 1 RAMB36 | `make synth` | Yosys `synth_xilinx`. Not available from simulation |
| Gates on the longest path | 10 | `make depth` | Yosys netlist. Not available from simulation |

Clocks per simulated cycle need real tiles: [rtl/README.md](../../../rtl/README.md#numbers).

## Code coverage

What the covergroups cannot show: which RTL lines and which signal bits the tests never exercise.
`make coverage` builds the testbench twice more with Verilator's `--coverage-line
--coverage-toggle` in `build/cov/` (the normal build stays without it, since coverage slows the
simulation): with 3 tile responders, where it runs every test of `make regress` (10), and with 16,
the most the cluster has, so tile numbers use all 4 bits. With 16 there is no tile number at or
above `TILES`, so that build runs 7 tests: not `rows_missing_test` and `rows_closure_test`, which
need one, and not `rows_count_test`, which does not depend on `TILES`; `rows_error_test` leaves out
its causes that need one. Each test runs once on `SEED`; [`tools/coverage.py`](../../../../tools/coverage.py)
merges the 17 data files. A line point is one block of statements. A toggle point is one bit in one
direction, so a bit has two. The tile's files are counted because `rtl/cluster.f` compiles them
into the cluster. With 16 tiles the per-tile ports have more bits, so the totals are larger than
with 3 alone.

Every point is hit by a test or listed with its reason in
[`coverage_exclude.txt`](coverage_exclude.txt). `make coverage` runs `tools/coverage.py --strict`:
it fails on a point neither hit nor excluded, on an exclusion that excludes nothing and on one
that matches a hit point.

Measured 2026-12-06 from a clean tree (`git clean -xfdq`), `JOBS=2`: `SEED=1` 495 s with both
builds, `build/cov/` 1.7 GB. The same numbers on seeds 2, 3 and 4 (177 s to 194 s each, builds
reused). Measured again after the tile-load check was added, and after the entry word
(2026-12-08, `SEED=1`, `JOBS=2`): the points are the same. The entry word adds no point:
`load_wdata` keeps its 75 bits and the table its 30.

| RTL file | Line hit | Line excluded | Line total | Toggle hit | Toggle excluded | Toggle total |
|---|---:|---:|---:|---:|---:|---:|
| `../tile/rtl/tile_pkg.sv` | 0 | 0 | 0 | 0 | 0 | 0 |
| `cluster_pkg.sv` | 0 | 0 | 0 | 0 | 0 | 0 |
| `../tile/rtl/tile_sdp_ram.sv` | 6 | 0 | 6 | 226 | 0 | 226 |
| `cluster_ctrl.sv` | 23 | 0 | 23 | 585 | 63 | 648 |
| `cluster_exchange.sv` | 44 | 0 | 44 | 2,038 | 0 | 2,038 |
| `cluster.sv` | 0 | 0 | 0 | 2,019 | 63 | 2,082 |
| Total | 73 | 0 | 73 | 4,868 | 126 | 4,994 |

| Exclusion reason | Points | What |
|---|---:|---|
| Forbidden by the specification | 64 | Bit 0 of each tile's first flip-flop row (`ctrl_ff_base`, `tile_cfg_ff_base`): `cfg_ff_base` is even ([tile specification](../../tile/README.md), ports) |
| Counter bits a simulation cannot reach | 62 | `cycles` bits 16 to 31, in `cluster` and `cluster_ctrl` (bit 16 rises, only its fall is excluded). `rows_count_test` takes bits 0 to 15 up and down in 65,540 runs, 28 s |

## Run it

```bash
make regress                                  # the 10 tests with 3 tiles
make regress TILES=2                          # the same with 2 tiles
make sim TEST=rows_stall_test SEED=7          # one test
make mutants                                  # the 5 planted RTL bugs
make coverage                                 # line and toggle coverage of the RTL
make regress AW=12                            # the same tests with tiles of 4,096 rows, in build/aw12/
```

Logs go to `build/rows<TILES>/logs/`. One build takes about 3 minutes with `JOBS=4`.

**Simulator notes.** Verilator 5.055, UVM 2017-1.0, `--timing`, `+define+UVM_NO_DPI`, as for
the tile. Verilator has 2 states, so an `X` in the reference is 0 and is compared.

## Status

| Date | Code | Result |
|---|---|---|
| 2026-12-04 | Specification only | Planned. No testbench yet |
| 2026-12-04 | RTL, row-level and design-level UVM, tiles inside the cluster | 8 of 8 row-level tests passed with 2 and with 3 tiles, closure 100%. 5 of 5 design-level tests passed on `acc2` and `acc3`. 3 of 3 planted RTL bugs caught, and the changed exchange entry on both splits |
| 2026-12-05 | Holding register on the exchange table, `XCHG_LAG` = 5, missing-tile reads answered | 9 of 9 row-level tests passed with 2 and with 3 tiles, closure 100%. 5 of 5 design-level tests passed on `acc2` and `acc3`. 4 of 4 planted RTL bugs caught, and the changed exchange entry on both splits |
| 2026-12-05 | Tiles with `MIN_DIST` = 4, random tile programs without reads closer than 4, `acc2` and `acc3` compiled with latency 4 | 9 of 9 row-level tests passed with 2 and with 3 tiles, closure 100% (102 and 104 runs). 5 of 5 design-level tests passed on `acc2` and `acc3`, 53 + 39 and 61 + 39 clocks per simulated cycle. 4 of 4 planted RTL bugs caught, and the changed exchange entry on both splits |
| 2026-12-05 | The cluster alone: tiles moved to `system_cluster` at the top level, tile responder, tile input rules in `cluster_sva`. Design-level tests moved to the top level | 9 of 9 tests passed with 2 and with 3 tiles, closure 100% (102 and 104 runs), 0 responder rule breaks. 4 of 4 planted RTL bugs caught by 3 of 3 tests each. Results above are from this run |
| 2026-12-05 | The responder raises `tile_error` at a random clock of the run; `a_tile_error_seen`; `c_tile_access_before_start` and `c_tile_error_in_run` counted and required by `rows_closure_test`; `c_tile_access_at_done` removed (no correct cluster can hit it); `rows_random_test` starts every other set's runs right after the inputs; the tile error in `rows_error_test` 3 times | Clean tree (`git clean -xfdq`), `JOBS=2`. `make regress`, seeds 1 and 2: 9 of 9, 0 mismatches, 0 assertion errors, 0 responder rule breaks, closure 100.0% (108 runs); cover hits 30 and 3 on both seeds. `make regress TILES=2`, seed 1: 9 of 9, closure 100.0% (106 runs), hits 30 and 3. `make mutants`: 4 of 4 planted bugs caught by 3 of 3 tests each. `make lint` clean. `tools/check_repo.py` 0 problems |
| 2026-12-05 | `tile_error_offset` in `cluster_agent_cfg`; `rows_error_test` raises its 3 tile errors 2 clocks after `tile_start`, at random and in the clock of `tile_done`; `c_tile_error_at_done` counted (required with the responder); planted bug `BUG_ERR_AT_DONE`, `BUGS` 5 bits, per-bug mutant tests | Clean tree (`git clean -xfdq`), `JOBS=2`. `make regress`, seeds 1 and 2: 9 of 9, 0 mismatches, 0 assertion errors, closure 100.0% (108 runs), cover hits 30, 2, 1 on both. `make regress TILES=2`, seed 1: 9 of 9, closure 100.0% (106 runs), hits 30, 2, 1. Planted bugs: 5 of 5 caught, bits 0 to 3 by 3 of 3 tests, bit 4 by 2 of 2 through `a_tile_error_seen` only. `make lint` clean. `tools/check_repo.py` 0 problems |
| 2026-12-06 | Code coverage closed: a 16-tile coverage build; `rows_random_test` with all-ones and all-zeros program words and random first flip-flop rows; a table of 700; a tile error on every tile; `rows_count_test`; `coverage_exclude.txt`, `make coverage` strict | `make coverage` from a clean tree, `JOBS=2`, seeds 1, 2, 3, 4 each by itself: passed, every point hit or excluded (table above). `make regress SEED=1,2,3,4`: 40 of 40 runs passed (10 tests). `make mutants SEED=1`: 5 of 5 bugs caught, 14 of 14 runs |
| 2026-12-06 | Tile-load check: `cluster_tile_monitor` and the scoreboard compare every program word and first flip-flop row on the tile side with the load port | `make coverage` from a clean tree, `JOBS=2`, seeds 1, 2, 3, 4 each by itself: passed, the same points. `make regress SEED=1,2,3,4`: 40 of 40 runs passed, 0 tile loads wrong. `make mutants SEED=1`: 5 of 5 bugs caught, 14 of 14 runs. Top level `make rows-regress SEED=1` (real tiles, no tile monitor): 9 of 9 passed |
| 2026-12-08 | The copy entry's load word (sizes proposal, step 2): `xchg_entry` in `cluster_pkg`, the build-time check in `cluster.sv`; entries loaded in the new form, odd entries with ones above the used bits, `cg_xchg_word` | `make regress`, seed 1: 10 of 10, 0 mismatches, 0 assertion errors, closure 100.0% (110 runs). `make regress TILES=2`, seed 1: 10 of 10, closure 100.0% (108 runs). `make mutants`: 5 of 5 caught, 14 of 14 runs. `make coverage`, `SEED=1`: passed, the same points. `make synth`: 292 LUT (+ 23 SRL), 269 FF, 1 RAMB36, as before. `make lint` clean. The top level is not moved yet: `make rows-regress` not run |
| 2026-12-09 | `AW` a build-time choice (sizes proposal, step 3): `make AW=<n>`; `cg_run`'s long bins end at `XCHG_DEPTH`; the long table's flip-flop base and the random first flip-flop rows follow `ROWS` | `AW` 10, `JOBS=2`: `make regress` with 3 and 2 tiles, seeds 1 and 2, every row the same as before the change; `make mutants`: the same counts, 5 of 5 caught; `make coverage`: lines 73 of 73, toggles 4,868 hit and 126 excluded of 4,994, strict passed. `AW` 12: `make regress` with 3 and 2 tiles, seeds 1 and 2, 10 of 10 each, `rows_closure_test` at 100% (110 and 108 runs, seed 1); `make mutants AW=12`: 5 of 5 caught. `AW` 11: `make regress` with 3 and 2 tiles, seed 1, 10 of 10 each |

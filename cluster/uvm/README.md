# cluster test plan

**What the cluster must do, which test shows it, and what decides pass or fail.** All testing is
UVM. The specification is [../README.md](../README.md).

**Planned.** The rule is that a part's `uvm/` tests only that part. These tests still run with
the real tiles inside the cluster. Moving them to the [top-level tests](../../uvm/README.md) and
giving the cluster a test with no tiles is planned.

## How correctness is decided

| Level | What runs | Compared with | Why that is trusted |
|---|---|---|---|
| Rows (`rows/`) | Random programs on every tile and a random exchange table | A model: one instruction-set model per tile, the same one the [tile](../../tile/uvm/README.md) is checked against, plus the copy of every exchange entry | The tile model is already proven against the tile. The copy is one assignment per entry |
| Design (`design/`) | The tile's test design `acc`, split over 2 and over 3 tiles by the compiler | 64 copies of the design's own RTL, one per lane | It is the design itself |

Assertions (`sva/cluster_sva.sv`) are bound into the cluster, and the tile's own
(`../../tile/uvm/sva/tile_sva.sv`) into every tile. Both run in every test at both levels.

![Row-level environment](../docs/img/tb.svg)

## Requirements

| # | The cluster must | Test | Coverage | Checked by |
|---|---|---|---|---|
| C1 | Load a program word, a first flip-flop row, an exchange entry and the table length into the right place | Every test loads through the port | `cg_load`: kind x tile, and a bad tile | Scoreboard: every row read back after the run |
| C2 | Write and read a row of the named tile, `HOST_RD_LAT` = 5 clocks from `row_re` to `row_rvalid` | `rows_host_test`: every row of every tile, tiles taking turns clock by clock | `cg_row`: tile x write or read | Scoreboard, `a_read_latency`, `a_rvalid_has_a_cause` |
| C3 | Start every tile on the same clock and wait for all of them | `rows_length_test`: each tile in turn ends last, then all equal | `cg_end`: which tile ends last; equal lengths | `a_tiles_start_together`, `a_tile_starts`, `a_wait_for_all_tiles` |
| C4 | Copy every exchange entry, in order, after the run | `rows_xchg_test`: 0, 1, 300 and 1,024 entries. `rows_random_test`: 0 to 200 | `cg_table`: 5 length bins. `cg_entry`: source x destination tile | Scoreboard |
| C5 | Stall the exchange when its next read is for the tile a write reaches in that clock | `rows_stall_test`: tables that turn round between two tiles every 1 to `XCHG_LAG` + 1 = 6 entries | `cg_stall`, `cg_burst`: 1 to `XCHG_LAG` = 5 stalls in a row | Scoreboard (run length), `a_one_access_per_tile` |
| C6 | Keep `busy` high for L + 9 + X + S + 7 clocks and pulse `done` once | Every test | `cg_run`: 1-40, 41-200, 201-1,023, 1,024+ clocks | Scoreboard, `a_run_length`, `a_done_is_one_pulse`, `a_done_means_idle` |
| C7 | Set `error` for a tile error, and for a tile at or above `TILES` in a load, a row access or an exchange entry, and for a table length above `XCHG_DEPTH` | `rows_error_test`: each cause after a reset | `cg_error`: 5 causes | Scoreboard, `a_error_sticky` |
| C8 | Count finished runs in `cycles` | Every test | | Scoreboard, `a_cycles_count_runs` |
| C9 | Run a split design exactly as its RTL | `acc_smoke_test`, `acc_random_test`, `acc_mixed_test`, `acc_corner_test`, `acc_reset_test`, on `acc2` and `acc3` | The design's own coverage (`acc_coverage`) | Scoreboard against the 64 RTL copies, `acc_sva` |
| C10 | Reach 100% of the row-level coverage model | `rows_closure_test`: every sequence in one run | All 9 covergroups | The test fails below 100% |
| C11 | Answer a row read of a tile at or above `TILES` with 0 after 5 clocks and set `error`; ignore a row write there | `rows_missing_test`: 3 runs, each followed by reads and writes of missing tiles between reads of real tiles, clock by clock | `cg_row`: the bad tile x write or read | Scoreboard, `a_missing_tile_reads_0`, `a_read_latency` |

## Row-level environment (`rows/`)

| Component | File | Job |
|---|---|---|
| `cluster_item` | `rows/agent/cluster_item.sv` | One host operation: loads, row writes, row reads, a run or a reset |
| `cluster_driver` | `rows/agent/cluster_driver.sv` | Drives `cluster_if`. Reads are pipelined, one `row_re` per clock |
| `cluster_monitor` | `rows/agent/cluster_monitor.sv` | Passive. Reports every load, row write, row read, run (with its `busy` clocks) and reset |
| `rows_model` | `rows/env/rows_model.sv` | One `isa_model` per tile (compiled in from the tile), the first flip-flop rows, the table, `error`, `cycles` |
| `rows_scoreboard` | `rows/env/rows_scoreboard.sv` | Replays what the monitor saw on the model. Checks every row read, `error`, `cycles` and the run length |
| `rows_coverage` | `rows/env/rows_coverage.sv` | 9 covergroups, fed by the scoreboard |
| `rows_set` | `rows/seq/rows_set.sv` | One random program per tile (from the tile's `isa_gen_pkg`) and a table that keeps both table rules |
| 9 virtual sequences | `rows/seq/rows_*_vseq.sv` | One per test |

The tile's `isa_gen_pkg`, `isa_model` and `isa_skip_name_check` are compiled in from
`../../tile/uvm/isa/`, not copied.

## Assertions (`sva/cluster_sva.sv`)

| Assertion | Rule |
|---|---|
| `a_start_only_when_idle`, `a_no_host_access_while_busy` | The host protocol |
| `a_read_latency`, `a_rvalid_has_a_cause` | A row read is answered after `HOST_RD_LAT` = 5 clocks, and only then, for any tile number |
| `a_missing_tile_reads_0` | A row read of a tile at or above `TILES` is answered with 0 |
| `a_done_is_one_pulse`, `a_done_means_idle`, `a_cycles_count_runs` | The end of a run |
| `a_error_sticky` | `error` stays high until reset |
| `a_tiles_start_together`, `a_tile_starts` | Every tile starts on the clock after `start` |
| `a_one_access_per_tile` | No tile gets a read and a write in one clock |
| `a_wait_for_all_tiles` | No exchange read before every tile has ended. Ends are tracked here, not taken from `cluster_ctrl` |
| `a_run_length` | `busy` lasts L + X + S + 9 + 7 clocks. L and X come from the tiles and the load port; S counts `xchg_stall` |
| `c_stall`, `c_long_stall`, `c_host_read` | Cover points |

## Design-level environment (`design/`)

The tile's design-level environment with the cluster in the tile's place. These tile classes
are compiled in unchanged from `../../tile/uvm/design/`: `lane_stim`, `cycle_item`,
`cycle_result`, `lanes_cfg`, `batch_seq`, `ref_monitor`, `lanes_scoreboard`, `skip_name_check`,
`lanes_base_test`, and every `acc` stimulus, coverage class and test.

| Component | File | Job |
|---|---|---|
| `design_driver` | `design/agent/design_driver.sv` | Loads every `tile<k>/prog.hex`, the first flip-flop rows, `xchg.hex` and the starting rows. Each cycle: writes the input rows of every tile that reads them, runs, reads the outputs. Counts clocks |
| `design_monitor` | `design/agent/design_monitor.sv` | Passive. Collects the output rows, `HOST_RD_LAT` clocks after each read |
| `design_env` | `design/env/design_env.sv` | Driver, monitor, the tile's `ref_monitor` and `lanes_scoreboard`. Named `lanes_env` by a typedef, so the tile's base test builds it |

The map comes from the compiler's `cluster_map_pkg.sv`, which also exports its names as
`design_map_pkg` for the tile's `ref_lanes_if` and `ref_lanes.sv`.

| Split | Tiles x instructions | Programs | Exchange |
|---|---|---|---|
| `acc2` | 2 x 20 | 19, 20 instructions | 15 entries, 1 stall |
| `acc3` | 3 x 16 | 16, 14, 9 instructions | 26 entries, 2 stalls |

On one tile `acc` takes 38 instructions, so neither split fits on fewer tiles.

## Results

All on 2026-12-05, seed 1. `cycles` is runs for row-level tests and simulated cycles for
design-level tests. Every test: 0 mismatches, 0 assertion errors.

| Test | 2 tiles: runs, coverage | 3 tiles: runs, coverage |
|---|---|---|
| `rows_smoke_test` | 3, 40.8% | 3, 36.9% |
| `rows_random_test` | 60, 71.2% | 60, 72.4% |
| `rows_host_test` | 3, 29.7% | 3, 30.9% |
| `rows_length_test` | 6, 62.3% | 8, 58.0% |
| `rows_xchg_test` | 8, 76.2% | 8, 77.4% |
| `rows_stall_test` | 12, 61.5% | 12, 63.4% |
| `rows_error_test` | 7, 72.2% | 7, 67.8% |
| `rows_missing_test` | 3, 53.6% | 3, 47.9% |
| `rows_closure_test` | 102, **100.0%** | 104, **100.0%** |

`make rows-regress TILES=2` and `make rows-regress TILES=3`. Coverage is per test; only the
closure test must reach 100%.

| Test | `acc2`: cycles, lanes passed | `acc3`: cycles, lanes passed |
|---|---|---|
| `acc_smoke_test` | 40, 64/64 | 40, 64/64 |
| `acc_random_test` | 500, 64/64 | 500, 64/64 |
| `acc_mixed_test` | 300, 64/64 | 300, 64/64 |
| `acc_corner_test` | 200, 64/64 | 200, 64/64 |
| `acc_reset_test` | 300, 64/64 | 300, 64/64 |

`make design-regress`. `acc_mixed_test` compares 153,600 output bits per split, none skipped.

## Do the tests fail when they should?

Each planted RTL bug is one bit of the `BUGS` parameter (`rtl/cluster_pkg.sv`), off by default.
`make mutants` builds the cluster with one bit set at a time and runs `rows_random_test`,
`rows_stall_test` and `rows_length_test` with 3 tiles; each must fail. Then it changes one
exchange entry of `acc3` (`uvm/flip_entry.py`) and runs `acc_mixed_test`, which must fail.
Results of 2026-12-05, seed 1.

| Planted problem | `BUGS` | Row mismatches: random, stall, length | Assertions that fire | Result |
|---|---|---|---|---|
| The exchange skips its last entry | `4'b0001` | 163, 24, 21 | `a_run_length` (54 in `rows_random_test`) | Caught by all 3 tests |
| The stall is switched off | `4'b0010` | 1,792, 481, 79 | `a_one_access_per_tile` (1,602 in `rows_random_test`) | Caught by all 3 tests |
| The exchange starts when the first tile ends, not the last | `4'b0100` | 1,796, 598, 127 | `a_wait_for_all_tiles`, `a_run_length`, and the tile's host-while-busy rule (3,645 in `rows_random_test`) | Caught by all 3 tests |
| The holding register takes the next table entry on a stall | `4'b1000` | 1,036, 182, 42 | None: only the scoreboard sees it | Caught by all 3 tests |
| Bit 0 of entry 0's `dst_row` flipped: a mailbox is never filled | `xchg.hex` | `acc3`: 7,472 output mismatches, 56 of 64 lanes; `acc2` (`make fault-demo SPLIT=2`): 7,250, 56 of 64 | | Caught on both splits |

The 8 lanes that pass with the changed entry run `acc_idle_stim`, which never enables the
accumulator, so the stale mailbox holds the right value.

## Measurements

| Number | Value | Run | Source |
|---|---|---|---|
| Clocks per simulated cycle, `acc` on one tile | 48 + 26 host I/O | `make perf` in `../../tile` | Counted by the UVM driver |
| Same, `acc2` | 53 + 39 host I/O | `make perf SPLIT=2` | Counted by `design_driver` |
| Same, `acc3` | 61 + 39 host I/O | `make perf SPLIT=3` | Counted by `design_driver` |
| LUTs, flip-flops, block RAM without the tiles | 290 (+ 23 SRL), 269, 1 RAMB36 | `make synth` | Yosys, tile as a black box. Not available from simulation |
| Gates on the longest path | 10 | `make depth` | Yosys netlist. Not available from simulation |

## Run it

```bash
make regress                                  # row-level tests (TILES=3), then design-level on acc2 and acc3
make rows-regress TILES=2                     # every row-level test with 2 tiles
make sim TEST=rows_stall_test SEED=7          # one row-level test
make design-sim SPLIT=2 DESIGN_TEST=acc_random_test
make mutants                                  # planted RTL bugs, then a changed exchange entry
make fault-demo SPLIT=2                       # only the changed exchange entry
make perf SPLIT=3                             # clocks per simulated cycle
```

Logs go to `build/rows<TILES>/logs/` and `build/acc<SPLIT>/logs/`. Each UVM build takes about
2 minutes with `JOBS=2`.

**Simulator notes.** Verilator 5.055, UVM 2017-1.0, `--timing`, `+define+UVM_NO_DPI`, as for
the tile. Verilator has 2 states, so an `X` in the reference is 0 and is compared.

## Status

| Date | Code | Result |
|---|---|---|
| 2026-12-04 | Specification only | Planned. No testbench yet |
| 2026-12-04 | RTL, row-level and design-level UVM | 8 of 8 row-level tests passed with 2 and with 3 tiles, closure 100%. 5 of 5 design-level tests passed on `acc2` and `acc3`. 3 of 3 planted RTL bugs caught, and the changed exchange entry on both splits |
| 2026-12-05 | Holding register on the exchange table, `XCHG_LAG` = 5, missing-tile reads answered | 9 of 9 row-level tests passed with 2 and with 3 tiles, closure 100%. 5 of 5 design-level tests passed on `acc2` and `acc3`. 4 of 4 planted RTL bugs caught, and the changed exchange entry on both splits |
| 2026-12-05 | Tiles with `MIN_DIST` = 4, random tile programs without reads closer than 4, `acc2` and `acc3` compiled with latency 4 | 9 of 9 row-level tests passed with 2 and with 3 tiles, closure 100% (102 and 104 runs). 5 of 5 design-level tests passed on `acc2` and `acc3`, 53 + 39 and 61 + 39 clocks per simulated cycle, unchanged. 4 of 4 planted RTL bugs caught, and the changed exchange entry on both splits. Results above are from this run |

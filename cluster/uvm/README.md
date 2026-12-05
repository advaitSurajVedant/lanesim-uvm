# cluster test plan

**What the cluster must do, which test shows it, and what decides pass or fail.** All testing is
UVM. The specification is [../README.md](../README.md).

These tests run the cluster alone: control and exchange, no tiles. A tile responder plays every
tile on the cluster's tile side. The cluster with real tiles is tested at the
[top level](../../uvm/README.md), with this same environment.

## How correctness is decided

| What runs | Compared with | Why that is trusted |
|---|---|---|
| Random programs for every tile and a random exchange table, loaded, run and read back through the host side | A model: one instruction-set model per tile, the same one the [tile](../../tile/uvm/README.md) is checked against, plus the copy of every exchange entry | The tile model is already proven against the tile. The copy is one assignment per entry |

The tile responder answers the tile side as [tile/README.md](../../tile/README.md) specifies a
tile. It uses its own `isa_model` per tile, separate from the scoreboard's. A row read back by
the host has gone through the cluster twice: out of the tile side to the responder, and back.

Assertions (`sva/cluster_sva.sv`) are bound into the cluster and run in every test. They check
the host side and every rule a tile puts on its inputs.

![Row-level environment](../docs/img/tb.svg)

## Requirements

| # | The cluster must | Test | Coverage | Checked by |
|---|---|---|---|---|
| C1 | Load a program word, a first flip-flop row, an exchange entry and the table length into the right place | Every test loads through the port | `cg_load`: kind x tile, and a bad tile | Scoreboard: every row read back after the run |
| C2 | Write and read a row of the named tile, `HOST_RD_LAT` = 5 clocks from `row_re` to `row_rvalid` | `rows_host_test`: every row of every tile, tiles taking turns clock by clock | `cg_row`: tile x write or read | Scoreboard, `a_read_latency`, `a_rvalid_has_a_cause` |
| C3 | Start every tile on the same clock and wait for all of them | `rows_length_test`: each tile in turn ends last, then all equal | `cg_end`: which tile ends last; equal lengths | `a_tiles_start_together`, `a_wait_for_all_tiles`, `a_tile_start_idle` |
| C4 | Copy every exchange entry, in order, after the run | `rows_xchg_test`: 0, 1, 300 and 1,024 entries. `rows_random_test`: 0 to 200 | `cg_table`: 5 length bins. `cg_entry`: source x destination tile | Scoreboard |
| C5 | Stall the exchange when its next read is for the tile a write reaches in that clock | `rows_stall_test`: tables that turn round between two tiles every 1 to `XCHG_LAG` + 1 = 6 entries | `cg_stall`, `cg_burst`: 1 to `XCHG_LAG` = 5 stalls in a row | Scoreboard (run length), `a_tile_one_access` |
| C6 | Keep `busy` high for L + 9 + X + S + 7 clocks and pulse `done` once | Every test | `cg_run`: 1-40, 41-200, 201-1,023, 1,024+ clocks | Scoreboard, `a_run_length`, `a_done_is_one_pulse`, `a_done_means_idle` |
| C7 | Set `error` for a tile error, and for a tile at or above `TILES` in a load, a row access or an exchange entry, and for a table length above `XCHG_DEPTH` | `rows_error_test`: each cause after a reset | `cg_error`: 5 causes | Scoreboard, `a_error_sticky` |
| C8 | Count finished runs in `cycles` | Every test | | Scoreboard, `a_cycles_count_runs` |
| C10 | Reach 100% of the coverage model | `rows_closure_test`: every sequence in one run | All 9 covergroups | The test fails below 100% |
| C11 | Answer a row read of a tile at or above `TILES` with 0 after 5 clocks and set `error`; ignore a row write there | `rows_missing_test`: 3 runs, each followed by reads and writes of missing tiles between reads of real tiles, clock by clock | `cg_row`: the bad tile x write or read | Scoreboard, `a_missing_tile_reads_0`, `a_read_latency` |
| C12 | Keep every rule of a tile's inputs on the tile side | Every test | `c_tile_access_before_start`, `c_tile_access_at_done` | `a_tile_*` (below); the responder reports each break as an error |

C9, running a design split by the compiler, needs real tiles. It is tested at the
[top level](../../uvm/README.md) (`make design-regress`).

## Environment (`rows/`)

| Component | File | Job |
|---|---|---|
| `cluster_item` | `rows/agent/cluster_item.sv` | One host operation: loads, row writes, row reads, a run or a reset |
| `cluster_driver` | `rows/agent/cluster_driver.sv` | Drives `cluster_if`. Reads are pipelined, one `row_re` per clock |
| `cluster_monitor` | `rows/agent/cluster_monitor.sv` | Passive. Reports every load, row write, row read, run (with its `busy` clocks) and reset |
| `cluster_tile_responder` | `rows/agent/cluster_tile_responder.sv` | Plays `TILES` tiles on `cluster_tile_if`, below |
| `cluster_tile_agent` | `rows/agent/cluster_tile_agent.sv` | Holds the responder. Built when `cluster_agent_cfg.tile_responder` = 1, the default |
| `rows_model` | `rows/env/rows_model.sv` | One `isa_model` per tile (compiled in from the tile), the first flip-flop rows, the table, `error`, `cycles` |
| `rows_scoreboard` | `rows/env/rows_scoreboard.sv` | Replays what the monitor saw on the model. Checks every row read, `error`, `cycles` and the run length |
| `rows_coverage` | `rows/env/rows_coverage.sv` | 9 covergroups, fed by the scoreboard |
| `rows_set` | `rows/seq/rows_set.sv` | One random program per tile (from the tile's `isa_gen_pkg`) and a table that keeps both table rules |
| 9 virtual sequences | `rows/seq/rows_*_vseq.sv` | One per test |

The tile's `isa_gen_pkg`, `isa_model` and `isa_skip_name_check` are compiled in from
`../../tile/uvm/isa/`, not copied.

**Reuse at the top level.** `uvm/system_cluster/tb_system_cluster_rows_top.sv` compiles this
environment unchanged on `system_cluster`, the cluster wired to real tiles. Only the top module
is new. It sets `tile_responder` = 0, so the real tiles answer.

## Tile responder

Clock edge e is the edge that samples the cluster's outputs of clock e.

| Tile side input | The responder |
|---|---|
| `tile_prog_we[k]` | Stores `tile_prog_wdata` at `tile_prog_addr` in tile k's program |
| `tile_row_we[k]` | The row lands at edge e + 2. Its physical row comes from the row field, the first flip-flop row of clock e, and the bank |
| `tile_row_re[k]` | The row is taken at edge e + 2 the same way, and is on `tile_row_rdata[k]` at edge e + `ROW_RD_LAT` (4). In every other clock `tile_row_rdata[k]` is random |
| `tile_start` | Every tile runs its program with its first flip-flop row of clock e, N instructions. Busy in clocks e + 1 to e + N + 9; `tile_done[k]` high in clock e + N + 10 only, with `tile_error[k]` |
| `rst_n` low | Clears busy, done, error, the bank and the accesses in flight. Programs and rows stay |

It reports a rule break when a tile is written, read or loaded while busy, gets `tile_start`
while busy, gets a row write and a row read in one clock, or sees its first flip-flop row change
from the clock before `tile_start` to its last busy clock.

| Where it differs from a real tile | Effect on the tests |
|---|---|
| The whole program runs at edge e + 3, in the model, not one instruction per clock | None: the cluster cannot reach a tile's rows while it runs |
| `tile_error` rises with `tile_done`. A real tile raises it in the clock of the faulty instruction | The cluster's `error` rises later in the run here. The scoreboard checks `error` after the run, so a cluster that lost a mid-run `tile_error` would be caught only at the top level |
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
| `c_stall`, `c_long_stall`, `c_host_read` | Cover points |

The tile input rules. A tile counts as busy from the clock after `tile_start` to the clock
before its `tile_done`, as its `busy` output would.

| Assertion | Rule on the tile side | The tile's rule ([tile/README.md](../../tile/README.md)) |
|---|---|---|
| `a_tile_one_access` | No `tile_row_we[k]` and `tile_row_re[k]` in one clock | One row access per clock |
| `a_tile_quiet_while_busy` | No row access and no `tile_prog_we[k]` while tile k is busy. The clock before `tile_start` and the clock of `tile_done` are allowed | No access and no program write while busy |
| `a_tile_ff_base_steady` | `tile_cfg_ff_base[k]` the same from the clock before `tile_start` to the last busy clock | `cfg_ff_base` steady over a run |
| `a_tile_ff_base_even` | `tile_cfg_ff_base[k]` even | `cfg_ff_base` even |
| `a_tile_start_idle` | No `tile_start` while a tile is busy | `start` only while idle |
| `c_tile_access_before_start`, `c_tile_access_at_done` | Cover points: an access in the two allowed clocks | |

## Results

All on 2026-12-05, seed 1, the cluster alone with the responder. `cycles` is runs. Every test:
0 mismatches, 0 assertion errors, 0 responder rule breaks.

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

`make regress TILES=2` and `make regress`. Coverage is per test; only the closure test must
reach 100%. With 3 real tiles at the top level (`make rows-regress`) every number is the same.

With 1 tile, 7 of 9 tests pass. `rows_xchg_test` and `rows_closure_test` stop: their tables of
300 and 1,024 entries do not fit the rows of 1 tile ("only 150 of 300 table entries fit the
rows"). This is a limit of the test, not of the cluster.

## Do the tests fail when they should?

Each planted RTL bug is one bit of the `BUGS` parameter (`rtl/cluster_pkg.sv`), off by default.
`make mutants` builds the cluster with one bit set at a time and runs `rows_random_test`,
`rows_stall_test` and `rows_length_test` with 3 tiles and the responder; each must fail. Results
of 2026-12-05, seed 1.

| Planted problem | `BUGS` | Row mismatches: random, stall, length | What else fires, in `rows_random_test` | Result |
|---|---|---|---|---|
| The exchange skips its last entry | `4'b0001` | 163, 24, 21 | `a_run_length` 54 | Caught by all 3 tests |
| The stall is switched off | `4'b0010` | 1,790, 483, 79 | `a_tile_one_access` 1,602; 1,602 responder rule breaks | Caught by all 3 tests |
| The exchange starts when the first tile ends, not the last | `4'b0100` | 1,825, 600, 127 | `a_tile_quiet_while_busy` 1,860, `a_wait_for_all_tiles` 1,725, `a_run_length` 60; 1,860 responder rule breaks | Caught by all 3 tests |
| The holding register takes the next table entry on a stall | `4'b1000` | 1,036, 182, 42 | None: only the scoreboard sees it | Caught by all 3 tests |

A changed exchange entry of a split design is shown at the top level (`make fault-demo`).

## Measurements

| Number | Value | Run | Source |
|---|---|---|---|
| LUTs, flip-flops, block RAM, `TILES` = 2 | 292 (+ 23 SRL), 269, 1 RAMB36 | `make synth` | Yosys `synth_xilinx`. Not available from simulation |
| Gates on the longest path | 10 | `make depth` | Yosys netlist. Not available from simulation |

Clocks per simulated cycle need real tiles: [rtl/README.md](../../rtl/README.md#numbers).

## Run it

```bash
make regress                                  # the 9 tests with 3 tiles
make regress TILES=2                          # the same with 2 tiles
make sim TEST=rows_stall_test SEED=7          # one test
make mutants                                  # the 4 planted RTL bugs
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

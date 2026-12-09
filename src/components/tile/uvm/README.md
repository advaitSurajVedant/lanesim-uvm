# tile test plan

**What the tile must do, which test shows it, and what decides pass or fail.** All testing is UVM.
The tile's specification is [../README.md](../README.md).

## How correctness is decided

The tile is checked at two levels. Each catches different bugs.

| Level | What runs | The tile's answer is compared with | Why that is trusted |
|---|---|---|---|
| Instruction (`isa/`) | Random and directed programs | A model of the instruction set | The model is about 60 lines and has no pipeline. It takes the tile's `MIN_DIST` |
| Design (`design/`) | A compiled design, 64 lane tests per run | The same design's Verilog in Verilator, one copy per lane | Verilator never sees the tile or the compiler |

Assertions (`sva/tile_sva.sv`) are bound into the tile and run in every test at both levels.

**Instruction level**

![Instruction-level environment](../docs/img/tb_isa.svg)

**Design level**

![Design-level environment](../docs/img/tb_design.svg)

## Requirements

| # | The tile must | Test | Coverage | Checked by |
|---|---|---|---|---|
| T1 | Execute `LUT`, `NOP`, `EDGE` | `isa_smoke_test`, `isa_random_test` | Opcode, source kind, destination kind, table kind | Model |
| T2 | Give a reader the newest value of a row written `MIN_DIST` to 5 slots earlier (forwarding), and the stored value from 6 slots on | `isa_bypass_test`, `isa_hazard_test` | Distance x source slot (28 bins); two writes in flight to one row | Model, `a_fwd_used`, `a_no_fwd` |
| T2a | Set `error` for a LUT that reads a row 1 to `MIN_DIST` - 1 slots after its write, and never for a legal read, a `NOP` or an empty slot. The run still ends with `done` | `isa_dist_test`, `isa_bypass_test` | Distance x error | Model, `a_close_read_flagged`, `a_close_has_a_cause` |
| T3 | Run programs shorter than the pipeline | `isa_short_test` | Run length 1, 2-5, 6-40, 41+ | Model, `a_run_length` |
| T4 | Swap every flip-flop at `EDGE`, over many cycles | `isa_ff_test` | `bank` at start x run length | Model, `a_edge_flips_bank` |
| T5 | Let the host write and read every row, with either value of `bank` | `isa_host_test` | Directed: all 2^`AW` rows (1,024 at `AW` 10) | Model, `a_read_latency` |
| T6 | Set `error` for an unknown opcode, a source outside its memory bank, and a program with no `EDGE`, and run the next program normally | `isa_error_test` | Unknown opcode; ran off the end; error flag; `c_bad_bank` | Model, `a_bad_bank_flagged` |
| `isa_top_test` | Every row written and read by the host with the first flip-flop row at `ROWS` / 2 + 2^`CMP_LO_W` + 2^(`CMP_LO_W` - 1) (560 at `AW` 10): in the upper half, in the middle of both halves, flip-flop pairs above it on both banks. Then 1 random program of `PROG_DEPTH` / 2 + 1 words (513 at `AW` 10), 8 flip-flop pairs in the top 16 rows, 3 runs | The top address bits and the compare by halves (T13, T14) |
| T7 | Reach 100% of the coverage model, for the `MIN_DIST` it is built with | `isa_closure_test` | All eight covergroups | The test fails below 100% |
| T8 | Run a compiled design exactly as its RTL does, in 64 lanes | `acc_smoke_test`, `acc_random_test`, `acc_mixed_test`, `acc_corner_test`, `acc_reset_test` | Accumulator events | Verilator reference, design assertions |
| T9 | Keep the host protocol and the run length (N + 9 clocks) | Every test | | Assertions |
| T10 | Use the right `bank` for a row access in the clock before `start` and in the first clock after `busy` falls, and return a row written in the clock before its read | `isa_port_test` | `cg_port`: write and read before start, write and read after done, read after write | Model, `a_row_port_no_clash` |
| T11 | Swap the flip-flop rows for every legal `cfg_ff_base`: its high compare half (`CMP_HI_W` bits, 9:5 at `AW` 10) any value, its low half (`CMP_LO_W` bits, 4:0) any even value | `isa_ffbase_test` | `cg_ff_base`: 2^`CMP_HI_W` values of the high half, 2^(`CMP_LO_W` - 1) of its bits above bit 0 (32 and 16 at `AW` 10) | Model |
| T12 | Count `EDGE`s in `cycles` past 2^16 | `isa_count_test` | Code coverage: `cycles` bits 0 to 15 both ways | Model (`cycles` after every run) |
| T13 | Reach the top address bits at every `AW`: a row in the upper half of the rows and the last row, read and written by LUTs and by the host; a first flip-flop row in the upper half; a program longer than half the program memory | `isa_top_test`, `isa_host_test` | `cg_top_row`: lower half, upper half, last row x LUT or host. `cg_top_run`: `cfg_ff_base` in the lower or upper half; a program ended by `EDGE` up to half the program memory, or longer | Model |
| T14 | Compare a row with `cfg_ff_base` by halves: rows whose high half is below, equal to or above that of `cfg_ff_base`, each with a low half below, or at or above, its low half | `isa_top_test`, `isa_ffbase_test`, `isa_host_test` | `cg_cmp`: high half (below, equal, above) x low half (below, at or above), 6 bins, over every source and destination of a LUT and every host access | Model |

## Do the tests fail when they should?

A passing testbench is only worth something if it fails on a broken design.

| Planted problem | Run | Expected |
|---|---|---|
| No forwarding of a result 4 slots old (`BUGS` bit 1) | `make mutants` | Mismatches in `isa_bypass_test` and `isa_hazard_test`; `a_fwd_used` fires |
| No forwarding of a result 5 slots old (`BUGS` bit 2) | `make mutants` | Mismatches in `isa_bypass_test` and `isa_hazard_test`; `a_fwd_used` fires |
| A read closer than `MIN_DIST` does not set `error` (`BUGS` bit 3) | `make mutants` | `error` differs from the model in `isa_dist_test` and `isa_bypass_test`; `a_close_read_flagged` fires |
| The row port answers a read one clock early (`BUGS` bit 0) | `make mutants` | Mismatches in `isa_host_test` and `isa_port_test` |
| The top bit of a row's address is dropped on the way to the state memory (`BUGS` bit 4) | `make mutants`, `make mutants AW=12` | Mismatches in `isa_host_test` and `isa_top_test`: rows of the upper half land on rows of the lower half |
| A wrong design: reset only works when enabled | `make bug-demo` | The design's checks fire. The tile still matches the RTL |
| One flipped bit in the program | `make fault-demo` | Scoreboard mismatches |

`BUGS` is a parameter of the tile with one bit per planted bug (`tile_pkg`). The mutants are built
with the default `MIN_DIST` = 4, where the paths for 4 and 5 are the only ones. On seeds 1 to 8
(`make mutants SEED=1,2,3,4,5,6,7,8`, 2026-12-06) each of the 4 was caught by both of its tests
on all 8 seeds.

## Instruction-level environment (`isa/`)

| Class | File | Job |
|---|---|---|
| `host_item` | `isa/agent/host_item.sv` | One host operation: load a program, write rows, run, read rows, reset. `no_gap` starts it in the clock after the previous one; `no_wait` ends a read without waiting for the answers |
| `tile_driver` | `isa/agent/tile_driver.sv` | Drives the host port. Reads are pipelined, one `row_re` per clock |
| `tile_monitor` | `isa/agent/tile_monitor.sv` | Passive. Reports every program write, row write, run, row read and reset, and row accesses at the edges of a run. A run is reported at the top of its `done` clock |
| `isa_model` | `isa/env/isa_model.sv` | The instruction set: rows, the `bank` bit, the memory bank rule, the read-after-write rule (`MIN_DIST`), `LUT`, `EDGE`, errors. A row it has no value for is marked undefined |
| `isa_scoreboard` | `isa/env/isa_scoreboard.sv` | Replays what the monitor saw on the model. Checks every row read the model has a value for, `error` and `cycles` |
| `isa_coverage` | `isa/env/isa_coverage.sv` | Covergroups on what the tile really ran |
| `isa_vseq_base` | `isa/seq/isa_vseq_base.sv` | `run_prog()`: load a program, run it, read every row back. `run_prog_flagged()`: the same between two resets, for a program with a read too soon |
| `isa_prog` | `isa/isa_gen_pkg.sv` | A program and its row map. `randomize()` picks the knobs, `build()` the instructions |

### Random programs

| Knob | Range | Effect |
|---|---|---|
| `n_slots` | 1-120, weighted to 9-60 | Program length before `EDGE` |
| `p_hazard` | 0-90% | Share of sources that read a result `MIN_DIST` to 7 slots old |
| `p_close` | 0% unless a test sets it | Share of sources that read a result 1 to `MIN_DIST` - 1 slots old: reads the tile must flag |
| `p_nop` | 0-30% | NOPs between instructions, which shift the distances |
| `p_ff_dst` | 0-50% | LUTs that write a flip-flop's next row |
| `ff_base` | 48, 200, `ROWS` - 24 (1,000 at `AW` 10) | Where flip-flop pairs start, including near the top of the address space |
| `n_ff`, `n_in` | 1-8, 1-6 | Flip-flop pairs, input rows |

Every generated program keeps the memory bank rule. With `p_close` = 0 it also keeps every read
at least `MIN_DIST` slots after its write: a source that would be closer reads a constant instead.
Tests tighten the knobs with inline constraints (`isa_hazard_test`: `p_hazard >= 70`,
`p_nop <= 5`; `isa_dist_test`: `p_close` = 25%, `p_hazard >= 30`, `p_nop <= 10`).

`MIN_DIST` comes from the build: `make isa-regress MIN_DIST=n` builds the tile, the model, the
programs and the coverage for n, in `build/isa_md<n>/`. Without it, the tile's default, 4.

### Tests

| Test | Programs | For |
|---|---|---|
| `isa_smoke_test` | 1 hand-written | The environment works |
| `isa_bypass_test` | 56 single-hazard programs (distance 1-7 x source slot 0-3 x NOP or LUT filler): below `MIN_DIST` `error` is expected, `MIN_DIST` to 5 the forwarded value, 6 and 7 the stored one. All four sources reading results `MIN_DIST` to `MIN_DIST` + 3 slots old. Youngest write wins, with writes at `MIN_DIST` to 7 slots only. Chains of 2, 5 and 30 that read `MIN_DIST` and `MIN_DIST` + 1 back. A flip-flop's next row written and its current row read 1 slot later (no error, no forwarding). `EDGE` right behind a write | The check below `MIN_DIST`, each forwarding path by itself, and the cases around them |
| `isa_short_test` | `EDGE` alone, `NOP` + `EDGE`, 1 to 6 LUTs | Programs shorter than the pipeline |
| `isa_random_test` | 60 random x 4 runs | General |
| `isa_hazard_test` | 60 random with dense hazards, legal distances only | Forwarding under load |
| `isa_ff_test` | 31 random with many flip-flop writes, 12 runs each | `bank` across many `EDGE`s |
| `isa_host_test` | Every row written and read, across 2 `EDGE`s | Host port and the `bank` bit |
| `isa_port_test` | 4 flip-flop pairs, 6 rounds: current rows written in the clock before `start` and read in the first clock after `busy` falls; reads in the clock before `start`; a write after `done` and its read in the next clock | The row port at both edges of a run |
| `isa_dist_test` | 60 random programs with reads 1 to `MIN_DIST` - 1 slots after their write planted in random source slots (at least one per program), 2 runs, a reset before and after each | `error` for a read too soon, predicted by the model; the run still ends with `done` |
| `isa_ffbase_test` | 2^`CMP_HI_W` + 1 random (33 at `AW` 10, 65 at 11 and 12), 2 runs each. The high compare half of `ff_base` walks every value and the low half every even value (`ff_walk`); the last program has `ff_base` 48 | Flip-flop rows at every legal `cfg_ff_base` |
| `isa_count_test` | 1 random program of 1 slot, run 65,540 times back to back (14 s), then every row read back. `+RUNS=n` | `cycles` past 2^16 |
| `isa_error_test` | 4 LUTs, each with source k in bank 3 - k; unknown opcodes 7 to 15; `PROG_DEPTH` LUTs (1,024 at `AW` 10) and no `EDGE`; then a normal program | `error`; stopping at the end of program memory; the next program after it |
| `isa_closure_test` | All of the above in one simulation, but `isa_count_test` (`ff_walk` with 1 run per program). `isa_top_test` comes last, after a reset, so the tests before it keep their random choices | Coverage closure |

`+PROGS=n` and `+RUNS=n` scale the random tests. `SEED=n` changes every random choice.

### Coverage model

| Covergroup | Coverpoints | Crosses |
|---|---|---|
| `cg_raw`, per source of every LUT | Distance back to the latest write of that row: none, 1, 2, 3, 4, 5, 6+. Below `MIN_DIST` the bins are error bins, `MIN_DIST` to 5 forwarded, 6+ stored. Source slot 0-3. Whether a second write to the same row is in flight at a legal distance and has to lose. `error` after the run | Distance x slot (28 bins). Distance x error, with (below `MIN_DIST`, no error) ignored. Priority x slot (weight 0 when `MIN_DIST` >= 5, where it cannot happen) |
| `cg_instr` | Opcode (`NOP`, `LUT`, `EDGE`, unknown). Source kind. Destination (row, flip-flop next). Table (all 0, all 1, copy, other) | |
| `cg_run` | `bank` at start. Length (1, 2-5, 6-40, 41+, all `PROG_DEPTH`). Ended by `EDGE` or ran off the end. `error` | `bank` x length |
| `cg_port` | Row write before start, row read before start, write after done, read after done, read after write | |
| `cg_ff_base` | `cfg_ff_base` by compare halves: the high half (2^`CMP_HI_W` bins, 32 at `AW` 10). The low half without bit 0 (2^(`CMP_LO_W` - 1) bins, 16 at `AW` 10): bit 0 is 0 by the specification | |
| `cg_top_row`, every source and destination of a LUT and every host access | Physical row: lower half, upper half, last row. LUT or host | Row x LUT or host (6 bins) |
| `cg_top_run`, every run | `cfg_ff_base` in the lower or upper half. Length of a run ended by `EDGE`: up to `PROG_DEPTH` / 2, or longer | |
| `cg_cmp`, every row field the tile compares with `cfg_ff_base` | High half of the address against the high half of `cfg_ff_base`: below, equal, above. Low half: below, at or above | High x low (6 bins) |

Single tests stay below 100% by design: only `isa_error_test` can run off the end.
`isa_closure_test` runs everything and must reach 100% on all eight groups. The coverage a test prints is the mean of the eight.

## Assertions (`sva/tile_sva.sv`)

| Assertion | Checks |
|---|---|
| `a_start_only_when_idle`, `a_no_host_access_while_busy` | The host protocol |
| `a_read_latency`, `a_rvalid_has_a_cause` | A read is answered exactly `ROW_RD_LAT` = 4 clocks later, and never without a request |
| `a_row_port_no_clash` | Stage T of the row port never holds an access in a clock with a DEC2 read or a WB write |
| `a_start_starts`, `a_idle_pipeline_empty` | A run begins on `start`; nothing is in flight while idle |
| `a_run_length` | A run of N instructions is busy for exactly N + 9 clocks |
| `a_run_ends_at_wb`, `a_done_is_one_pulse`, `a_done_means_idle` | The end of a run |
| `a_bank_flips_only_at_edge`, `a_edge_flips_bank` | The `bank` bit |
| `a_cycles_next_ready` | The cycle counter's next value, worked out ahead of time, is ready at `EDGE` |
| `a_ff_writes_use_next_bank` | A LUT never writes a flip-flop's current row (a compiler rule) |
| `a_ff_base_even`, `a_ff_base_stable` | The rules for `cfg_ff_base` |
| `a_bad_bank_flagged` | A source outside its memory bank raises `error` 3 clocks later |
| `a_tt_copies_agree` | The copies of the truth-table register hold the same table |
| `a_close_read_flagged`, per source | A LUT that reads a row 1 to `MIN_DIST` - 1 slots after its write raises `error` 6 clocks after it is in DEC2 |
| `a_close_has_a_cause` | The tile's check fires only for a LUT that read a row too soon: never for a legal distance, a `NOP`, `EDGE` or an empty slot |
| `a_fwd_used`, per source and distance `MIN_DIST` to 5 | A read at that distance gets the select of its forwarding mux |
| `a_no_fwd`, per source and distance below `MIN_DIST` | No forwarding select for that distance is ever set |
| `c_fwd`, `c_close`, per source and distance | Cover: each forwarding path is used, and each distance below `MIN_DIST` is flagged, from each source slot |
| `c_edge`, `c_ran_off`, `c_host_read`, `c_bad_bank` | Cover: each way a run ends, a host read, a bank error |
| `c_access_before_start`, `c_access_after_done` | Cover: a row access in the clock before `start`, and in the `done` clock |

Assertion failures are reported through `uvm_error`, so they count in the UVM summary and the
simulation runs to the end.

## Design-level environment (`design/`)

A design is a folder in `designs/` with its Verilog and a `design.mk`. The example is a 4-bit
accumulator (`designs/acc`).

It answers two questions at once, for 64 tests per run:

1. **Does the tile compute what the RTL computes?** Every output bit of every lane is compared,
   every cycle, with the same RTL in Verilator.
2. **Is the design right?** The design's own checks (outputs named `fail*`, running on the tile)
   and its SystemVerilog assertions (running on the reference copies) must never fire.

### One simulated cycle

| Class | Does |
|---|---|
| `batch_seq` | Asks each lane's `lane_stim` for its next inputs: one `cycle_item` for 64 lanes |
| `lanes_driver` | Drives the 64 reference copies. Writes the tile's input rows (row for bit *b*, bit *i* = lane *i*). Pulses `start`, waits for `done`, checks that `error` is low. Reads the output rows. Gives the reference copies their clock edge |
| `tile_monitor` | Collects the tile's output rows |
| `ref_monitor` | Samples the reference outputs before their clock edge |
| `lanes_scoreboard` | Compares the two, lane by lane and bit by bit. Checks every `fail*` output is 0 |

The monitors never drive anything.

### Lane tests

A lane test is a `lane_stim` object. It picks one lane's inputs every cycle. Each lane has its
own seed.

| Lane test | `rst` | `en` | `in` | What it exercises |
|---|---|---|---|---|
| `random` | 3% | 70% | any | Everything, a little |
| `overflow` | 1% | 95% | 8-15 | Carry out on almost every add |
| `hold` | 2% | 25% | any | The sum holds while `in` keeps changing |
| `reset` | 35% | 50% | any | Resets, also while `en = 0` |
| `count` | never | always | 1 | Counting 0 to 15 and wrapping |
| `walk` | every 20 cycles | always | 1, 2, 4, 8 | One input bit at a time |
| `max` | never | always | 15 | The largest input |
| `idle` | never | never | any | The sum stays 0 |

### UVM tests

| Test | Lanes | Cycles |
|---|---|---:|
| `acc_smoke_test` | All `count` | 40 |
| `acc_random_test` | All `random`, 64 seeds | 500 |
| `acc_mixed_test` | 8 lane tests x 8 lanes | 300 |
| `acc_corner_test` | `overflow`, `max`, `walk`, `idle` in turn | 200 |
| `acc_reset_test` | `reset` and `hold` in turn | 300 |

`+CYCLES=n` changes the length and `SEED=n` the seeds.

### Checks on the design

| Where | What | Runs on |
|---|---|---|
| `sva/acc_sva.sv` | Reset clears the sum; an enabled cycle adds; a disabled cycle holds. Covers: overflow, reset while disabled, wrap to zero | All 64 reference copies. The failing copy's path names the lane |
| `designs/acc/acc_checked.v` | The same three rules as plain logic, outputs `fail[0..2]` | The tile, in every lane |

Verilator does not run covergroups at this level, so `acc_coverage` counts events (resets,
resets with `en = 0`, adds, holds, overflows, cycles with sum 0) from the reference monitor and
prints them after each test. A zero means the stimulus never reached that case.

## Measurements

| Number | Run | Source |
|---|---|---|
| Clocks per simulated cycle, run and host I/O | `make perf` | Counted by the UVM driver |
| LUTs, flip-flops, block RAM | `make synth` | Yosys. Not available from simulation |
| Gates on the longest path | `make depth` | Yosys netlist. Not available from simulation |

## Code coverage

What the covergroups cannot show: which RTL lines and which signal bits the tests never exercise.
`make coverage` builds the testbenches again with Verilator's `--coverage-line --coverage-toggle`
in `build/cov/` (the normal builds stay without it, since coverage slows the simulation). It merges
four builds: the instruction level at the default `MIN_DIST` (4), running every test of `make
isa-regress` (14); the instruction level at `MIN_DIST` 1 (every distance forwarded) and at 6
(none forwarded, every distance checked), each running those tests but `isa_count_test`, which
does not depend on `MIN_DIST` (13 each); and the design level, running every test of `make
regress` (5). Each test runs once on `SEED`; [`tools/coverage.py`](../../../../tools/coverage.py)
merges the 45 data files. A line point is one block of statements. A toggle point is one bit in
one direction, so a bit has two. The tool's header has the details.

Every point is hit by a test or listed with its reason in
[`coverage_exclude.txt`](coverage_exclude.txt). `make coverage` runs `tools/coverage.py --strict`:
it fails on a point neither hit nor excluded, on an exclusion that excludes nothing and on one
that matches a hit point.

Measured 2026-12-06 from a clean tree (`git clean -xfdq`), `JOBS=2`: `SEED=1` 727 s with all four
builds, `build/cov/` 3.2 GB. The same numbers on seeds 2, 3 and 4 (191 s to 197 s each, builds
reused).

| RTL file | Line hit | Line excluded | Line total | Toggle hit | Toggle excluded | Toggle total |
|---|---:|---:|---:|---:|---:|---:|
| `tile_pkg.sv` | 0 | 0 | 0 | 0 | 0 | 0 |
| `tile_sdp_ram.sv` | 7 | 0 | 7 | 496 | 0 | 496 |
| `tile_ctrl.sv` | 15 | 0 | 15 | 183 | 73 | 256 |
| `tile_fetch.sv` | 10 | 0 | 10 | 370 | 0 | 370 |
| `tile_decode.sv` | 14 | 0 | 14 | 840 | 6 | 846 |
| `tile_state.sv` | 17 | 1 | 18 | 2,240 | 4 | 2,244 |
| `tile_read.sv` | 14 | 8 | 22 | 3,270 | 0 | 3,270 |
| `tile_execute.sv` | 8 | 0 | 8 | 2,462 | 0 | 2,462 |
| `tile.sv` | 0 | 0 | 0 | 2,741 | 65 | 2,806 |
| Total | 85 | 9 | 94 | 12,602 | 148 | 12,750 |

The table above is from 2026-12-09, `make coverage SEED=1 JOBS=2` from an empty `build/cov/`
(900 s). Against 2026-12-06 two line points were added, no toggle point: `tile_state.sv` has the
planted bug `TILE_BUG_ROW_TOP` as an `if` in each bank's address logic, whose `if` arm is excluded
as constant by construction (`BUGS` is 0 in every build but its mutant) and whose implied `else`
is hit (16 to 18 lines).

`make coverage AW=12` builds in `build/aw12/cov/` with an exclusion file made from this one: the
two entries of `dec_ge_lo_tab` take the indexes 2^(`AW`/2) - 1 and - 2 (63 and 62). The same three
reasons, every point hit or excluded (2026-12-09, `SEED=1`, 1,048 s): lines 85 hit, 9 excluded, 94 in all;
toggles 13,646 hit, 148 excluded, 13,794 in all (the wider address and table signals).

| Exclusion reason | Points | What |
|---|---:|---|
| Constant by construction | 8 line, 9 toggle | `fwd_paths()` and `chk_paths()` in `tile_read` (8 line): they only compute the localparams `FWD` and `CHK`, at build time. Compare-table entry `dec_gt_hi_tab[0]` (0 > x, always 0) and the fall of `dec_ge_lo_tab[31]` (31 >= x, always 1 once loaded) |
| Forbidden by the specification | 7 | Bit 0 of `cfg_ff_base` and the fall of `dec_ge_lo_tab[30]` (false only for an odd `cfg_ff_base`): `cfg_ff_base` is even ([specification](../README.md), ports) |
| Counter bits a simulation cannot reach | 132 | `cycles` bits 16 to 31 (bit 16 rises, only its fall is excluded); bits 18 to 31 of `cycles_next` and 18 to 24 of `cycles_n2`, its adder worked out one byte per clock. `isa_count_test` takes `cycles` bits 0 to 15 up and down in 65,540 runs, 14 s |

## Run it

```bash
make isa-regress                              # every instruction-level test
make isa-regress MIN_DIST=6                   # the same for a tile built with MIN_DIST = 6
make isa-regress AW=12                        # the same for a tile of 4,096 rows, in build/aw12/
make isa-sim ISA_TEST=isa_hazard_test SEED=7  # one of them
make regress                                  # every design-level test, 64 lanes each
make sim TEST=acc_random_test SEED=7          # one of them
make mutants                                  # planted bugs, one build each
make bug-demo
make fault-demo
make coverage                                 # line and toggle coverage of the RTL, both levels
```

Logs go to `build/isa/logs/` and `build/<design>/logs/`, under `build/aw<n>/` for `AW` other than 10. `AW` works with every target but `depth` and `fwd-sweep`. The first build takes a few minutes.

### When a test fails

1. The result line shows which lanes failed, the lane test each ran and the first bad cycle,
   for example `17(hold@4)`.
2. The log names the cycle, the lane, the signal and both values:
   `cycle 2 lane 3 (random): carry is 0 on the tile but 1 in the reference RTL`
3. Run only that test again with the same seed.
4. `build/<design>/prog.lst` maps every row to its signal, so a wrong output row leads back to
   the LUTs that compute it.

### Add a design

1. Put the Verilog in `designs/<name>/`. One clock, rising edge. Name any check outputs `fail*`.
2. Write `designs/<name>/design.mk` (copy `designs/acc/design.mk`).
3. `make compile DESIGN=<name>`
4. Write a tests package like `design/acc_tests_pkg.sv`: one `lane_stim` class per kind of lane
   test and one UVM test per mix. Then `make regress DESIGN=<name>`.

### Simulator notes

- Tested with Verilator 5.052 and the UVM 2017-1.0 sources. Builds use `--timing` and `+define+UVM_NO_DPI`.
- Without DPI, UVM cannot check component names with regular expressions, so the testbenches
  swap in `skip_name_check`. `+UVM_TESTNAME` still works; most other `+UVM_*` options do not.
- The binaries need `z3` on the path at run time (Verilator's constraint solver). `make` adds it.

## Status

| Date | Code | Result |
|---|---|---|
| 2026-12-04 | Before the tile was split into one module per group of stages | 9 of 9 instruction-level tests passed with 100% coverage. 5 of 5 design-level tests passed. 6 of 6 mutants caught |
| 2026-12-04 | The tile split into one module per group of stages | 9 of 9 instruction-level tests passed with 100% coverage. 5 of 5 design-level tests passed. 6 of 6 mutants caught. Also proven equivalent to the unsplit tile with Yosys (2,852 compare points) |
| 2026-12-05 | Two register stages on the row port, `ROW_RD_LAT` = 4 | 10 of 10 instruction-level tests passed, closure at 100% on all four groups (723 runs). 5 of 5 design-level tests passed, 48 + 26 clocks per simulated cycle. 7 of 7 mutants caught |
| 2026-12-05 | `MIN_DIST` = 4, the read-after-write check, programs compiled with latency 4 | `make isa-regress`: 11 of 11 passed, closure at 100% on all four groups (811 runs). `make isa-regress MIN_DIST=1`: 11 of 11, closure 100% (843 runs). `make isa-regress MIN_DIST=6`: 11 of 11, closure 100% (787 runs). `make regress`: 5 of 5, 48 + 26 clocks per simulated cycle, `error` low after every run. `make mutants`: 4 of 4 caught (table below) |
| 2026-12-06 | Code coverage closed: coverage builds at `MIN_DIST` 1 and 6; `isa_ffbase_test` and `cg_ff_base`; `isa_count_test`; `isa_error_test` with every source slot outside its bank, opcodes 7 to 15 and a program after the one with no `EDGE`; `coverage_exclude.txt`, `make coverage` strict | `make coverage` from a clean tree, `JOBS=2`, seeds 1, 2, 3, 4 each by itself: passed, every point hit or excluded (table above). `make isa-regress SEED=1,2,3,4`: 52 of 52 runs passed (13 tests). `make regress SEED=1,2,3,4`: 20 of 20. `make mutants SEED=1`: 4 of 4 bugs caught, 8 of 8 runs |
| 2026-12-09 | `AW` a build-time choice (sizes proposal, step 3): compare halves from `CMP_HI_W` and `CMP_LO_W`, `isa_top_test`, `cg_top_row`, `cg_top_run`, `cg_cmp`, planted bug `TILE_BUG_ROW_TOP` (bit 4), `make AW=<n>` | `AW` 10, `JOBS=2`: `make isa-regress`, seeds 1 and 2, 14 of 14, every column of the 13 old tests the same as before but `cov` (the mean of 8 groups now, the 5 old groups' lines identical), closure 100% over 850 runs; `make regress`, seeds 1 and 2, 5 of 5, identical; `make mutants`: 5 of 5 caught, the 4 old with the same counts; `make coverage`: every point hit or excluded (table above). `AW` 12: `make isa-regress`, seeds 1 and 2, 14 of 14, closure 100% over 882 runs; `make regress`, seeds 1 and 2, 5 of 5; `make mutants`: 5 of 5 caught; `make coverage AW=12`: every point hit or excluded. `AW` 11: `make isa-regress` 14 of 14 (closure 882 runs), `make regress` 5 of 5, seed 1 |

Mutants, 2026-12-05 (`make mutants`, `SEED=1`, mismatches / SVA errors):

| Planted bug | `isa_bypass_test` | `isa_hazard_test` | `isa_dist_test` | `isa_host_test` | `isa_port_test` |
|---|---:|---:|---:|---:|---:|
| No forwarding 4 back (bit 1) | 83 / 103 | 2,945 / 4,060 | | | |
| No forwarding 5 back (bit 2) | 63 / 86 | 2,927 / 4,112 | | | |
| No check (bit 3) | 48 / 48 | | 120 / 2,718 | | |
| Row read one clock early (bit 0) | | | | 3,069 / 6 | 924 / 48 |

The top bit of a row's address dropped (bit 4), 2026-12-09 (`make mutants`, `SEED=1`, mismatches /
SVA errors): `isa_host_test` 1,536 / 0 and `isa_top_test` 3,436 / 0 at `AW` 10; 6,144 / 0 and
13,683 / 0 at `AW` 12. The other four bugs gave the same counts at `AW` 10 as in the table above.


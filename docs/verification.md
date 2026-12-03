# Verifying v1 and v2

v1 is checked at three levels. Each catches different bugs and takes a different amount of time,
so each has its own target.

| Level | What runs | Compared against | Build | Catches | Target |
|---|---|---|---|---|---|
| Lockstep | random programs on v0 and v1, same host signals | v0, row by row | seconds | any difference at all, fast | `make lockstep` |
| Instruction-level UVM | directed and random programs on v0 and v1 | an instruction-set model, per tile | ~4 min | which tile is wrong, and where; coverage | `make isa-regress` |
| Design-level UVM | a compiled design, 64 lane tests | 64 copies of the RTL in Verilator | ~4 min | end-to-end: compiler + tile + host port | `make regress` |

Underneath all three, `uvm/sva/tile_v1_sva.sv` is bound into every v1 instance and checks how the pipeline
behaves, not just what it computes.

## The instruction-level environment

```mermaid
flowchart LR
  subgraph test["isa_*_test"]
    vseq["virtual sequence<br/>(isa_vseq_base)"]
  end
  vseq -->|"same host_item"| s0["sequencer v0"]
  vseq -->|"same host_item"| s2["sequencer v1"]
  subgraph ag0["tile_agent v0"]
    s0 --> d0["driver"]
    m0["monitor"]
  end
  subgraph ag2["tile_agent v1"]
    s2 --> d2["driver"]
    m2["monitor"]
  end
  d0 --> t0["lanesim_tile_v0_sync"]
  d2 --> t2["lanesim_tile_v1<br/>+ tile_v1_sva"]
  t0 --> m0
  t2 --> m2
  m0 -->|"host_obs"| sb["isa_scoreboard<br/>model per tile"]
  m2 -->|"host_obs"| sb
  m2 -->|"host_obs"| cov["isa_coverage"]
```

| Part | File | Job |
|---|---|---|
| `host_item` | `uvm/isa/isa_uvm_pkg.sv` | one host operation: load a program, write rows, run, read rows |
| `tile_driver` | | drives one tile's host port; reads are pipelined, one `row_re` per clock |
| `tile_monitor` | | passive: reports every program write, row write, run (with clocks, `error`, `cycles`) and row read |
| `isa_model` | | the instruction set in ~40 lines: rows, bank rule, LUT, EDGE, errors |
| `isa_scoreboard` | | replays each tile's observations on its own model; checks every row read, the error flag and the cycle counter |
| `isa_coverage` | | covergroups on what v1 actually ran |
| `isa_vseq_base` | | sends each operation to both tiles at once; `run_prog()` loads, runs and reads back a program |
| `isa_prog` | `uvm/isa/isa_gen_pkg.sv` | a program and its row map; `randomize()` picks the knobs, `build()` the instructions |

Why a model as well as v0: if v1 alone disagrees with the model, the pipeline is wrong. If v0 and
v1 agree with each other but not with the model, the model (the reading of the spec) is wrong. The
scoreboard reports each tile separately, so the log says which case it is.

## Random programs

`isa_prog` has constrained-random knobs:

| Knob | Range | Effect |
|---|---|---|
| `n_slots` | 1-120, weighted to 9-60 | program length before EDGE |
| `p_hazard` | 0-90% | share of sources that read the result of 1-5 slots ago |
| `p_nop` | 0-30% | NOPs between instructions, which shift the distances |
| `p_ff_dst` | 0-50% | LUTs that write a flip-flop's next row |
| `ff_base` | 16, 48, 200, 1000 | where flip-flop pairs start, including near the top of the address space |
| `n_ff`, `n_in` | 1-8, 1-6 | flip-flop pairs, input rows |

A "recent" source is chosen with distance 1, 2 or 3 three times as often as 4, and 4 twice as often
as 5, so the bypass paths get most of the traffic. Tests tighten the knobs with inline constraints
(`isa_hazard_test`: `p_hazard >= 70`, `p_nop <= 5`).

## Tests

| Test | Programs | For |
|---|---|---|
| `isa_smoke_test` | 1 hand-written | the environment works |
| `isa_bypass_test` | 40 single-hazard programs (distance 1-5 x slot 0-3 x NOP or LUT gaps), all four sources in flight, youngest-write priority, chains of 2, 5, 30, a flip-flop's next row in flight while its current row is read, EDGE right behind a write | each bypass path by itself, and the cases around it |
| `isa_short_test` | EDGE alone, NOP + EDGE, 1-6 LUTs | programs shorter than the pipeline |
| `isa_random_test` | 60 random x 4 runs | general |
| `isa_hazard_test` | 60 random, dense hazards | the bypass under load |
| `isa_ff_test` | 31 random, many flip-flop writes, 12 runs each | the bank across many EDGEs |
| `isa_host_test` | every row written and read on both banks, across 2 EDGEs | host port and bank rule |
| `isa_error_test` | an unknown opcode; 1,024 LUTs and no EDGE | the error flag; stopping at the end of program memory |
| `isa_closure_test` | all of the above in one simulation | coverage closure: fails below 100% |

`+PROGS=n` and `+RUNS=n` scale the random tests; `SEED=n` changes every random choice.

## Coverage model

| Covergroup | Coverpoints | Crosses |
|---|---|---|
| `cg_raw` (per source of every LUT) | distance to the latest write of that row: none, 1, 2, 3, 4, 5+; source slot 0-3; whether a second in-flight write to the same row has to lose | distance x slot (24 bins); priority x slot |
| `cg_instr` | opcode (NOP, LUT, EDGE, unknown); source kind (constant, row, flip-flop current, flip-flop next); destination (row, flip-flop next); table (all 0, all 1, copy, other) | |
| `cg_run` | bank at start; length (1, 2-5, 6-40, 41+, the full 1,024); ended by EDGE or by running off the end; error flag | bank x length |

Each test reports its own coverage, so single tests stay below 100% by design (only
`isa_error_test` can reach "ran off the end"). `isa_closure_test` runs everything and must reach
100% on all three groups.

## Assertions (`uvm/sva/tile_v1_sva.sv`)

| Assertion | Checks |
|---|---|
| `a_start_only_when_idle`, `a_no_host_access_while_busy` | the host protocol |
| `a_read_latency_2`, `a_rvalid_has_a_cause` | reads answered exactly 2 clocks later, never spontaneously |
| `a_run_length` | a run of N issued instructions is busy for exactly N + 5 clocks |
| `a_idle_pipeline_empty` | nothing in flight while `busy` is low |
| `a_bank_flips_only_at_edge`, `a_edge_flips_bank`, `a_run_ends_at_wb` | the end of a run |
| `a_tt_copies_agree` | the 4 truth-table registers hold the same table |
| `a_ff_writes_use_next_bank` | the compiler rule that a LUT never overwrites a current flip-flop value |
| `a_no_hazard` (per source) | a bypass path that is switched off is never needed |
| `c_bypass_1/2/3` (per source) | cover: each path is used, from each source slot |

## Does the testbench find bugs?

A testbench that passes is only worth something if it fails on a broken design. `BYPASS` is a
3-bit parameter, one bit per bypass path, so each path can be removed on its own:

| Mutant | Lockstep (`make mutant-lockstep`) | UVM (`make mutant-demo`) |
|---|---|---|
| no 1-slot path (`110`) | caught: mismatches + `a_no_hazard` | |
| no 2-slot path (`101`) | caught | |
| no 3-slot path (`011`) | caught | |
| no bypass (`000`) | caught | `isa_bypass_test`: 148 mismatches; `isa_hazard_test`: 4,280 |

On the design side, `make bug-demo` (a wrong accumulator, caught by its own checks in 26 lanes) and
`make fault-demo` (one flipped bit in the compiled program, 2,151 mismatches) both run on v1.

## Running it

```bash
make lockstep                          # seconds; PROGS=400 SEED=3 for more
make isa-regress                       # all instruction-level tests
make isa-sim ISA_TEST=isa_hazard_test SEED=7
make regress                           # 64-lane design tests on v1
make regress TILE=v0                   # the same on v0
```

Logs go to `build/isa/logs/` and `build/acc/logs_uvm_v1/`. The UVM binaries need `z3` on PATH at
run time (Verilator's constraint solver); `make` adds OSS CAD Suite's `bin` to PATH, so run them
through `make` or add it yourself.

## v2

Everything above also runs on v2 (`rtl/lanesim_tile_v2.sv`), with the programs keeping v2's bank
rule (source *k* of a LUT in bank *k*, `addr[2:1] == k`):

| Level | v2 target | Result |
|---|---|---|
| Lockstep vs v0 | `make lockstep-v2` | ~5.9 million row reads over 5 seeds, 0 mismatches |
| Forwarding mutants (each of 5 paths off, all off) | `make mutant-lockstep-v2` | 6 of 6 caught |
| Instruction-level UVM | `make isa-regress-v2` | 9 of 9, closure 100% |
| UVM with no forwarding | `make mutant-demo-v2` | 204 / 4,827 mismatches |
| Design-level UVM | `make regress TILE=v2` (compiled with `lsc --banks 4`) | 5 of 5 |
| Bank allocator | `make fuzz-banks` | 300 random netlists, 0 failures |

The hand-written programs in `uvm/isa/isa_tests_pkg.sv` are bank-legal, so they run unchanged on v1 and
v2; the read-after-write distances go to 7 (v2 forwards 1-5 and reads the RAM from 6), and
`isa_error_test` starts with a LUT outside its bank, which v2 must flag. `uvm/sva/tile_v2_sva.sv` checks
the run length (N + 9 busy clocks), that a bank violation raises `error`, that `cfg_ff_base` holds
still during a run, that the precomputed cycle count is ready at EDGE, and, from its own history of
the last 5 writes, that no source ever needs a forwarding path that is switched off.

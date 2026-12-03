# The design-level UVM testbench

This page describes the 64-lane design tests (`make regress`). They run on v1 by default and on
v0 with `TILE=v0`. The instruction-level environment that checks v1 against v0 and a model is in
[verification.md](verification.md).

The testbench answers two questions at once, for 64 tests per run:

1. **Does the tile compute exactly what the RTL computes?** Every output bit of every lane is
   compared, every cycle, with the same RTL running in Verilator.
2. **Is the design right?** The design's own checks (`fail*` outputs, running on the tile) and its
   SystemVerilog assertions (running on the reference copies) must never fire.

## Files

| File | What it holds |
|---|---|
| `uvm/lanesim_if.sv` | `lanesim_if` (tile host port) and `ref_lanes_if` (inputs and outputs of the 64 reference copies) |
| `uvm/design/lanes_uvm_pkg.sv` | everything design-independent: items, sequence, driver, monitors, scoreboard, env, base test |
| `uvm/design/acc_tests_pkg.sv` | the accumulator's lane tests, coverage and UVM tests |
| `uvm/sva/tile_sva.sv` | assertions on the v0 tile, bound into `lanesim_tile_v0` |
| `uvm/sva/tile_v1_sva.sv` | assertions on the v1 pipeline, bound into `lanesim_tile_v1` |
| `uvm/sva/acc_sva.sv` | assertions on the accumulator, bound into every reference copy of `acc` |
| `uvm/design/tb_top.sv` | clock, reset, the tile, the 64 reference copies, `run_test()` |
| `bench/acc_smoke_tb.sv` | the no-UVM smoke test (`make smoke`) |
| `build/<design>/design_map_pkg.sv` | generated: which row holds each input and output bit |
| `build/<design>/ref_lanes.sv` | generated: 64 copies of the design's top module |

## One simulated cycle, as the testbench sees it

```
batch_seq      asks each lane's lane_stim for its next inputs      -> one cycle_item (64 lanes)
lanes_driver   1. drives the 64 reference copies' inputs
               2. writes the tile's input rows, transposed: row for bit b, bit i = lane i
               3. pulses start, waits for done (42 tile clocks on v1 for the accumulator, 37 on v0)
               4. asks for the tile's output rows, one row_re per clock; each comes back
                  2 clocks later with row_rvalid (marks each request for the monitor)
               5. raises `sample`, then gives the reference copies their clock edge
tile_monitor   collects the output rows             -> cycle_result (tile)
ref_monitor    samples the reference outputs before their clock edge -> cycle_result (RTL)
scoreboard     compares the two, lane by lane, bit by bit; checks every fail* output is 0
```

The monitors never drive anything. The driver marks output-row requests with `out_re`/`out_idx`
in the interface; the tile monitor queues each `out_idx` and pairs it with the next `row_rvalid`,
so it stays passive with pipelined reads.

## Lane tests

A lane test is a `lane_stim` object: it picks one lane's inputs every cycle. All of them reset
in cycle 0, and each lane gets its own seed for a small xorshift generator, so any lane replays
identically on any simulator.

| Lane test | rst | en | in | What it exercises |
|---|---|---|---|---|
| `random` | 3% | 70% | any | everything, a little |
| `overflow` | 1% | 95% | 8-15 | carry out on almost every add |
| `hold` | 2% | 25% | any | sum holding while in keeps changing |
| `reset` | 35% | 50% | any | resets, including while en = 0 |
| `count` | never | always | 1 | counting 0..15 and wrapping |
| `walk` | every 20 cycles | always | 1, 2, 4, 8 | one input bit at a time |
| `max` | never | always | 15 | the largest input (sum goes down by 1 each cycle) |
| `idle` | never | never | any | sum must stay 0 forever |

## UVM tests

| Test | Lanes | Cycles |
|---|---|---|
| `acc_smoke_test` | all `count` | 40 |
| `acc_random_test` | all `random`, 64 seeds | 500 |
| `acc_mixed_test` | 8 lane tests x 8 lanes: the batch | 300 |
| `acc_corner_test` | `overflow`, `max`, `walk`, `idle` in turn | 200 |
| `acc_reset_test` | `reset` and `hold` in turn | 300 |

Options: `+CYCLES=n` changes the length and `+SEED=n` the seeds, e.g.
`make sim TEST=acc_mixed_test SEED=42`.

## Assertions

**On the tile** (`uvm/sva/tile_sva.sv`):

| Assertion | Rule |
|---|---|
| `a_start_only_when_idle` | `start` only while idle |
| `a_no_host_writes_while_busy` | the host never writes rows or program while the tile runs |
| `a_edge_ends_cycle` | the clock after EDGE: `done` = 1 and `busy` = 0 |
| `a_edge_flips_bank` | EDGE flips `bank` |
| `a_bank_only_changes_on_edge` | nothing else touches `bank` |
| `a_done_is_one_pulse` | `done` lasts one clock |
| `a_ff_writes_use_next_bank` | a LUT never writes a flip-flop's current row (a compiler rule) |
| `a_ff_base_even` | flip-flop rows pair up |
| `a_no_error_flag` | no bad opcode, no program without EDGE |
| `a_run_finishes` | every run ends within program-memory length |

**On the accumulator** (`uvm/sva/acc_sva.sv`, in all 64 reference copies; the failing copy's path
names the lane):

| Assertion | Rule |
|---|---|
| `a_reset_clears_sum` | `rst \|=> sum == 0` |
| `a_enabled_cycle_adds` | `!rst && en \|=> sum == $past(sum) + $past(in)` |
| `a_disabled_cycle_holds` | `!rst && !en \|=> sum == $past(sum)` |
| `a_carry_is_bit_4` | `carry == (sum + in > 15)` |

Plus covers: overflow, reset while disabled, wrap to zero.

**Compiled onto the tile**: the same three sum rules as `fail[0..2]` in
`bench/designs/acc/acc_checked.v`. They run in every lane at tile speed, which is how assertions will
work once the reference simulator is no longer in the loop.

All assertion failures are reported through `uvm_error`, so they count in the UVM summary and the
simulation keeps going to the end.

## Coverage

Verilator does not run covergroups, so `acc_coverage` counts events directly from the reference
monitor and prints them after each test:

```
  resets                 1176
  resets with en = 0     522
  enabled adds           12232
  holds (en = 0)         5792
  adds that overflowed   5611
  cycles with sum = 0    5187
```

(`acc_mixed_test`, seed 1.) A zero in this list means the stimulus never reached that case.

## Simulator notes

- Verilator only recently learned to run the standard UVM library; this project is tested with
  Verilator 5.052. It builds with `--timing` (UVM needs delays and events) and
  `+define+UVM_NO_DPI`.
- Without DPI, UVM cannot check component names with regular expressions and would warn about
  every component, so `tb_top` swaps in `skip_name_check`. It also cannot read most `+UVM_*`
  options; `+UVM_TESTNAME` still works.
- Everything else is plain IEEE 1800 UVM 1.2/2017 and should run on other simulators too.

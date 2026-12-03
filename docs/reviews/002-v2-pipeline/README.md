# Design review 002: v2, the tile as a 6-stage pipeline around block RAM

| | |
|---|---|
| **Version** | v2: `tb/ref/lanesim_tile_v2.sv`, `rtl/lanesim_sdp_ram.sv` |
| **Commits reviewed** | `d66f31e` (v0 imported) onward |
| **Date** | 2026-12-03 |
| **Status** | Works in simulation. Matches v0 and the instruction-set model on 4.9 million row reads of random programs and on every directed hazard test; 64 of 64 lanes match the RTL on all 5 accumulator tests; instruction-level coverage reaches 100%. Synthesized with Yosys for 7-series (resource counts only); not placed, routed or timed yet. |
| **Previous review** | [001: the v0 single-cycle tile](../001-v0-single-cycle-tile/README.md) |
| **Next review** | 003: timing on a real part, cutting host I/O |

Review 001 called the pipelined tile "v1". It is built here as v2, the name the code uses.

## 1. Summary

- **What v2 is.** The same instruction set, program format and bank rule as v0, built as a
  6-stage pipeline (PC, IF, DEC, RD, EX, WB) around synchronous block RAM, issuing one
  instruction per clock. State lives in 4 copies, one per LUT source. A bypass forwards results
  1, 2 and 3 slots old, so any program that runs on v0 runs unchanged on v2.
- **What it proves.** v2 computes exactly what v0 computes. That was checked three ways: a lockstep
  bench, an instruction-level UVM environment with its own model, and the 64-lane design tests
  against the RTL. Each bypass path is necessary: switch off any one and the tests fail.
- **What it costs.** A run of N instructions takes N + 6 clocks instead of N + 1. The
  accumulator takes 42 clocks per simulated cycle instead of 37, or 66 instead of 61 with host
  I/O. In exchange, the memories move out of LUTs and into block RAM: v0 uses 3,400 LUTs plus
  2,160 RAM64M (8,640 more LUT sites) for its state; v2 uses 1,536 LUTs, 8 RAMB36 and 5 RAMB18.
- **What it is not.** It has not been placed and routed, so there is no clock frequency yet. All
  the speed argument rests on that number, and it is the first thing review 003 must measure.
- **Decision.** Keep 6 stages and the full bypass; do not go deeper (section 4.8). Next: timing on
  an Artix-7, then cut the host I/O, which is now a third of every simulated cycle.

## 2. What changed from v0

| v0 | v2 | Why | Effect (measured) |
|---|---|---|---|
| Single cycle, one instruction per clock | 6 stages, one instruction per clock | Block RAM only reads on a clock edge; each stage holds one RAM access or one level of logic | N + 6 clocks per run (was N + 1) |
| One state array, 4 asynchronous read ports | 4 block RAM copies, each with 1 read port; every write goes to all 4 | A block RAM has 2 ports; one is the write | 8 RAMB36 instead of 2,160 RAM64M |
| Program in LUT RAM | Program in block RAM, 1024 x 75 | Same reason | 5 RAMB18 |
| Results visible to the next instruction | Bypass from WB and the 2 writes before it | A result reaches the RAM 4 slots after it issues | 0 NOPs needed for any program |
| EDGE takes 1 clock | EDGE stops fetch, squashes the slot behind it, flips the bank when it leaves WB | Earlier LUTs must land first | 5 clocks of drain per run |
| Truth table: one register, fan-out 64 | 4 copies, each feeding 16 lanes | Keeps the widest net in EX short | +48 flip-flops |
| `row_rdata` combinational | `row_re`, then `row_rdata` with `row_rvalid` 2 clocks later | The host reads through copy 0's RAM port | v0 wrapped to match: one testbench for both |

## 3. The whole flow in one picture

![v2 pipeline block diagram](../../img/v2_pipeline.svg)

The same program, clock by clock, with the three ways row 20 reaches a reader:

![v2 pipeline timing](../../img/v2_timing.svg)

(Drawn by `scripts/draw_timing.py`.)

## 4. Element by element

### 4.1 The stages

**What.** One instruction enters PC every clock and leaves WB 5 clocks later.

| Stage | Holds | Does |
|---|---|---|
| PC | `pc`, `fetching` | program RAM reads `prog[pc]` on the clock edge |
| IF | program RAM output | bank rule turns 5 row fields into physical rows; EDGE (or the last address) stops fetching |
| DEC | `dec_*` | the 4 physical source rows go to the 4 RAM copies' read ports |
| RD | RAM latch, `rd_*` | the RAMs read |
| EX | RAM output register, `ex_*`, 4 truth-table copies | bypass, then 64 16-to-1 muxes |
| WB | `wb_*` | `y` is written into all 4 copies; EDGE ends the run here |

**Why.** Each stage holds one thing that has to finish inside a clock: a RAM access, or a small
amount of logic. RD and EX are separate because the state RAM has its output register on
(`DO_REG` on 7-series), which takes the slow clock-to-out of the RAM array off the path into the
lane bank.

**Cost.** 5 clocks of latency per instruction, hidden by issuing one per clock, except at the end
of a run (section 4.4).

### 4.2 State in 4 copies

**What.** `g_state[0..3]`: four `lanesim_sdp_ram` instances, 1024 x 64 each. Copy *k* serves
source *k*. The write port of all four is driven by the same WB register.

**Why.** A LUT instruction reads 4 rows and writes 1 every clock: 5 accesses. A block RAM has 2
ports. One port of each copy is the write, so each copy gives one read per clock, and 4 reads per
clock needs 4 copies. Pipelining spreads an instruction's work over time but doesn't add ports.
Reading the 4 sources from one copy in 4 stages would still need 4 reads every clock, because 4
instructions would be in those 4 stages at once.

**Alternatives.** 2 copies at 1 instruction per 2 clocks (half the RAM, half the speed); 2 copies
double-pumped at 2x clock (half the RAM, and the RAM's own maximum frequency caps the tile at half
of it); fewer rows (1,024 is far more than the accumulator's 58).

**Cost.** 8 RAMB36 per tile for state. With the program's 5 RAMB18, about 10.5 RAMB36
equivalents, so 8 tiles need about 84: they fit an Artix-7 100T (135) but not a 35T (50).

### 4.3 Hazards and the bypass

**What.** A LUT writes its row at the end of WB, 5 clocks after it issues. A reader issued *d*
slots later reads the RAM at the end of its DEC, *d* + 2 clocks after the writer issued. The RAM
is read-first, so the reader sees the write only if *d* ≥ 4. For *d* = 1, 2, 3 the value is in
`wb`, `wb1` or `wb2` when the reader is in EX:

```systemverilog
// tb/ref/lanesim_tile_v2.sv, EX stage, for each source k
if      (BYPASS[0] && wb_valid && wb_wr && wb_dst  == ex_src[k]) opnd[k] = wb_y;   // 1 slot old
else if (BYPASS[1] && wb1_wr            && wb1_dst == ex_src[k]) opnd[k] = wb1_y;  // 2 slots old
else if (BYPASS[2] && wb2_wr            && wb2_dst == ex_src[k]) opnd[k] = wb2_y;  // 3 slots old
```

The compare is on physical rows. A flip-flop's next row (`48n`) and current row (`48`) are
different physical rows, so a write to `48n` in flight is never forwarded to a read of `48`
(`isa_bypass_test`, `ff_next_vs_current`). If two writes to one row are in flight, the youngest
wins (`youngest_wins_*`).

**Why a bypass and not NOPs.** The compiler can space reads instead (`lsc --latency 4`, section
4.7), and for `acc_checked` that costs nothing: its first level is 22 instructions wide, so no
read comes less than 5 slots after its write. But the bare `acc` needs 1 NOP at latency 4, and
small partitions of bigger designs will be like `acc`, not like `acc_checked`. The bypass costs
3 x 4 comparators of 10 bits and 4 x 64 4-to-1 muxes, and frees the compiler from timing rules.

**Cost.** The bypass mux sits in front of the lane bank in EX, so it is on the critical path the
place-and-route in review 003 has to measure.

### 4.4 EDGE: stopping and draining

**What.** EDGE is seen in IF. Fetch stops, and the slot behind it (already fetched) is squashed.
EDGE then moves down the pipeline like any instruction. When it reaches WB, every LUT before it
has been written, so the bank flips, `busy` drops and `done` pulses. A program with no EDGE stops
at the last address of program memory, sets `error`, and does not flip the bank.

**Cost.** A run of N instructions (EDGE included) is busy for exactly N + 5 clocks;
`tile_v2_sva` asserts that on every run. From `start` to `done` that is N + 6.

### 4.5 Truth-table fan-out

**What.** The 16-bit table drives one 16-to-1 mux in each of the 64 lanes. EX holds 4 copies of
it (`g_tt[0..3].q`), each feeding 16 lanes.

**Why.** One register driving 64 muxes spread across 64 slices is the widest net in EX. Four
copies are registered in the same stage, so they add no latency and no stage; they only shorten
the wires. The copies carry `keep`, `dont_touch` and `equivalent_register_removal = "no"`,
because their whole point is that they hold the same value, which is exactly what synthesis merges.
Yosys merged them anyway until the flip-flop cells themselves were marked (see `scripts/synth.sh`);
Vivado honours the RTL attributes.

**Cost.** 48 flip-flops (705 with one register, 753 with four). Whether it buys any clock
frequency is a place-and-route question for review 003; until then it is a reasonable default, not
a measured win.

### 4.6 The host port

**What.** As v0, except reads: raise `row_re` with `row_addr`; `row_rdata` is valid 2 clocks
later with `row_rvalid`. Copy 0's read port serves the host while the tile is idle. v0 is wrapped
in `lanesim_tile_v0_sync`, which registers its answer twice, so both tiles have the same port.

**Why.** It lets one driver and one monitor serve both tiles, so v0 and v2 can run side by side
in the same simulation and be compared directly.

### 4.7 Compiler: `--latency`

**What.** `lsc --latency L` schedules the LUTs so every read comes at least L slots after its
write. It fills gaps with ready LUTs (longest remaining path first) and pads with NOPs only when
none is ready.

| Design | L = 1 | L = 4 | L = 6 | L = 10 |
|---|---:|---:|---:|---:|
| `acc_checked` | 36 instructions | 36 (0 NOPs) | 36 (0) | 36 (0) |
| `acc` | 11 | 12 (1 NOP) | 16 (5) | — |

**Why.** It is what a v2 built without some bypass paths needs (`BYPASS` is a 3-bit parameter, one
bit per path), and it is how review 003 can measure what the bypass costs in clock frequency
against what it saves in NOPs. `make regress V2_BYPASS=0` runs the accumulator tests on a v2 with
no bypass at all; they pass because `acc_checked` already keeps every read 5 or more slots from
its write.

### 4.8 Why not more stages

The question: the program is a fixed stream, so why not 100 stages, or split each RAM read over
several stages to save RAM?

**Instructions depend on each other.** A deeper pipeline raises latency L, and a reader has to
wait L slots for its writer. At each level boundary the compiler can only fill the wait with
independent instructions. The scheduler (`schedule()` in `compiler/lanesim/compile.py`) on
`acc_checked`'s 3 levels gives:

| Latency (≈ stages − 2) | Slots, reordered | + drain | vs 6 stages |
|---:|---:|---:|---:|
| 4 (v2) | 35 | 38 | 1.0x |
| 10 | 35 | 44 | 1.2x |
| 20 | 48 | 67 | 1.8x |
| 50 | 108 | 157 | 4.1x |
| 98 (100 stages) | 204 | 301 | 7.9x |

A 100-stage tile would need a clock 8 times faster just to break even.

**The clock cannot go much faster.** A stage cannot be shorter than its slowest part that cannot
be split, and a block RAM read is one clocked hard block. v2 already gives each RAM read its own
stage, and EX is one 16-to-1 mux per lane (one slice). Past 6 to 8 stages, more stages add latency,
not frequency.

**Splitting reads does not save RAM.** Section 4.2: the number of copies is set by reads per
clock, not by when in the pipeline they happen.

**Deep pipelines cost area.** A 98-deep bypass is 4 x 97 comparators and a 98-to-1 mux of 64 bits
per source, which would itself need pipelining. Without a bypass, 100 stages of about 300 bits
each is about 30,000 flip-flops per tile; an Artix-7 35T has 41,600 in total.

**Where a deep pipeline does work.** Interleave independent programs (other tiles' partitions, or
other designs) one instruction each per clock, a barrel processor. Dependent instructions from the
same program are then K clocks apart, and a K-deep pipeline needs no waiting. That is the version
of the "fixed stream" idea that holds up, and it is a candidate for a later review.

## 5. Decision log

| Decision | Chosen | Alternatives | Why | Revisit when |
|---|---|---|---|---|
| Stage count | 6 | 5 (no RAM output register), 7+ | One RAM access or one mux per stage; deeper only adds latency (4.8) | Place-and-route shows a stage that does not fit |
| State copies | 4, 1 read port each | 2 at half rate; 2 double-pumped | 1 instruction per clock needs 4 reads per clock | BRAM becomes the limit on tiles per chip |
| Hazards | Full bypass (d = 1, 2, 3) | Compiler NOPs only | Any program runs unchanged; small partitions need it | Timing shows the bypass mux is the critical path |
| Bypass compare | Physical rows | Logical row fields | Next and current rows of a flip-flop are different rows | — |
| Truth-table copies | 4 | 1; 8 | Shortens the widest net in EX for 48 flip-flops | Timing data from review 003 |
| Host reads | Synchronous, through copy 0 | A 5th RAM copy for the host | Host reads only while idle; no extra RAM | Reading outputs while running (review 003) |
| Reference | v0, wrapped to v2's port, plus a model | v0 alone | A three-way check says which side is wrong | — |

## 6. Measurements

| Quantity | Value | Where it comes from |
|---|---:|---|
| Lockstep, v2 vs v0: row reads compared, 5 seeds x 400 programs x 4 runs | about 4.9 million, 0 mismatches | `make lockstep PROGS=400 SEED=1..5` |
| Instruction-level UVM tests passing | 9 of 9 | `make isa-regress` |
| Instruction-level coverage, all sequences in one run | 100% (3 covergroups) | `isa_closure_test`, seeds 1-4 |
| Design-level tests on v2 (accumulator, 1,340 cycles x 64 lanes) | 5 of 5, 0 mismatches | `make regress` |
| Bypass mutants caught (paths 1, 2, 3 off one at a time, and all off) | 4 of 4 | `make mutant-lockstep` |
| Bypass off, UVM: mismatches found by `isa_bypass_test` / `isa_hazard_test` | 148 / 4,280 | `make mutant-demo` |
| Planted design bug on v2 | caught in 26 lanes, 0 tile mismatches | `make bug-demo` |
| Planted program fault on v2 | 2,151 mismatches in 40 lanes | `make fault-demo` |
| Clocks per run of N instructions | N + 6 (busy N + 5, asserted) | `tile_v2_sva`, `a_run_length` |
| Accumulator, tile clocks per simulated cycle, v2 / v0 | 42 / 37 running, 66 / 61 with host I/O | `[CLOCKS]` line in the regress logs |
| v0 resources (Yosys, xc7) | 3,400 LUT + 2,160 RAM64M, 46 FF | `make synth` |
| v2 resources | 1,536 LUT, 753 FF, 8 RAMB36 + 5 RAMB18 | `make synth` |
| v2 with one truth-table register | 1,621 LUT, 705 FF | `make synth` |

## 7. Limitations and risks

| Limitation | Effect | Plan |
|---|---|---|
| No place-and-route | No clock frequency, so no time per simulated cycle yet | Review 003: Vivado or nextpnr-xilinx on an Artix-7 |
| Host I/O is serial | 24 of 66 clocks per simulated cycle on the accumulator | Double-buffer the input rows; stream outputs |
| Yosys resource counts | Not what Vivado will report | Compare in review 003 |
| Coverage is per test, merged only by running everything in one simulation | Per-test numbers below 100% are expected | Verilator coverage database merge, if it supports covergroups |
| Verilator needs z3 at runtime for `randomize()` | Running a binary outside `make` fails without it on PATH | `make` sets PATH; documented in the README |

## 8. Next steps

1. **Review 003: timing.** Place and route v2 on an Artix-7 and report the critical path. Questions:
   is EX (bypass + lane bank) the slowest stage; what do the 4 truth-table copies buy; what does
   `BYPASS=0` plus `lsc --latency 4` buy in frequency against the NOPs it costs.
2. **Cut host I/O.** Double-buffer input rows so the host writes cycle *c*+1's inputs while cycle
   *c* runs; read outputs as they are written.
3. **Interleaved tiles.** Measure a barrel version (section 4.8) against 8 separate tiles in the same
   RAM budget.

## 9. Reproduce every number

```bash
scripts/setup_tools.sh
make compile
make lockstep PROGS=400 SEED=1      # and SEED=2..5
make mutant-lockstep
make isa-regress
make mutant-demo
make regress
make regress TILE=v0
make regress V2_BYPASS=0
make bug-demo
make fault-demo
make synth
python3 compiler/lsc.py --top acc --latency 4 --out build/lat/acc_4 designs/acc/acc.v
```

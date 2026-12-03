# Design review 003: v2, banked state memory and a 10-stage pipeline

| | |
|---|---|
| Version | v2 (`rtl/lanesim_tile_v2.sv`), next to v1 (`rtl/lanesim_tile_v1.sv`, unchanged) |
| Question | Can the state memory shrink from 4 copies to 1, and can the pipeline be cut deeper for a faster clock on an ASIC, without stalls between dependent instructions? |
| Verification | lockstep against v0, instruction-level and design-level UVM, assertions, forwarding mutants, a compiler fuzzer (section 7) |
| Status | Works in simulation; synthesized; logic depth measured. Not placed and routed, and no ASIC library run: no clock frequency yet |

## 1. Summary

- **The idea that started this.** v1 reads the 4 sources of a LUT from 4 copies of the state memory.
  Why not read them from *one* memory, one source per stage, in 4 read stages, and use a quarter of
  the RAM? And stages are cheap as long as the distance from EX to WB, which is what a dependent
  instruction waits for, stays short; more stages should mean a faster clock.
- **What works and what doesn't.** The second half is right, and v2 is built on it: the only loop
  from one result to the next is EX to WB and back, one clock, and every other stage costs only
  drain clocks at the end of a run. The first half does not work as stated (section 2): staggered
  reads from one single-ported RAM still need 4 reads in every clock, because 4 instructions are in
  the 4 read stages at once. What does deliver the saving is **banking**: one copy of the state
  memory split into 4 banks, source *k* always read from bank *k*, with the compiler placing rows so
  that this holds.
- **Result.** State memory 4 x 256 x 64 bits (64 Kbit) instead of 4 x 1,024 x 64 (256 Kbit), still
  one instruction per clock, still no NOPs for dependent instructions. Longest path between
  registers: **6 gates** (unit delay, section 5), against 13 in v1 and an unregistered SRAM read
  followed by 14 gates. EX to the next EX: 5 gates.
- **Cost.** 4 more drain clocks per run (N + 10 instead of N + 6 from start to done); about twice
  the flip-flops (the operands of 4 instructions in flight are 64 bits wide) and a third more LUTs
  for the forwarding muxes; a compiler constraint that costs 2 copy instructions on the accumulator
  (36 to 38) and 5.7% on random netlists. The accumulator takes 48 clocks per simulated cycle
  running instead of 42 (72 instead of 66 with host I/O), so v2 is faster in time only if its clock
  is at least 1.14x (1.09x with I/O) faster than v1's. The longest-path numbers put v2's clock at
  about 1.8x v1's (section 5.1): about 1.6x faster per simulated cycle on the accumulator, 1.7x on
  long programs, where the drain clocks vanish. Place-and-route has to confirm it.

## 2. Why one RAM read in 4 stages is not enough

Take v1's read stage and split it in four: RD0 reads src0, RD1 reads src1, RD2 src2, RD3 src3, all
from the same RAM. The pipeline still starts one instruction per clock, so in any clock four
instructions are in the four read stages:

```
clock      t        t+1      t+2      t+3      t+4
RD0 (src0) I4       I5       I6       I7       I8
RD1 (src1) I3       I4       I5       I6       I7
RD2 (src2) I2       I3       I4       I5       I6
RD3 (src3) I1       I2       I3       I4       I5
           -------  -------  -------  -------  -------
reads      4        4        4        4        4        <- from ONE RAM, every clock
```

The number of reads per clock is fixed by the throughput, not by the pipeline: 4 sources per
instruction x 1 instruction per clock = 4 reads per clock, plus the write. Pipelining moves each
read to a different clock; it cannot make them fewer. A block RAM (or a standard ASIC SRAM macro)
gives 1 read and 1 write per clock, so the options are:

| Option | State memory | Instructions per clock | Constraint |
|---|---|---|---|
| v1: 4 copies, each 1R1W | 4 full copies: 256 Kbit | 1 | none |
| One copy, 4 reads in 4 stages | 64 Kbit | 1/4 (a read port is busy 4 clocks per instruction) | none |
| One 4-read-port memory | 64 Kbit of much bigger cells | 1 | a 4R1W register file costs roughly (ports)^2 in area; not a block RAM on an FPGA |
| **v2: one copy in 4 banks, each 1R1W** | **64 Kbit** | **1** | **source k of every LUT must be a row of bank k** |

Banking gets the saving because the four reads of an instruction go to four *different* RAMs: each
RAM still does one read per clock. The price is moved into the compiler, which has to put rows in
banks so that no LUT reads two rows of the same bank (section 4.2).

## 3. What changed from v1

| v1 | v2 | Why | Effect (measured) |
|---|---|---|---|
| 4 copies of 1,024 x 64, every write to all 4 | 4 banks of 256 x 64, a write to one | section 2 | 256 Kbit to 64 Kbit; 8 to 4 RAMB36 (a 256-row bank half-fills one) |
| Any row in any source slot | Source k from bank k (bank = `addr[2:1]`); rows 0-7 are a 0 and a 1 per bank | So the 4 reads hit 4 banks | `lsc --banks 4`; 2 copy LUTs on the accumulator |
| 6 stages | 10: PC, IF1, IF2, DEC1, DEC2, RD1, RD2, OP, EX, WB | Every SRAM access and its output register get a stage; long paths split (section 5) | N + 10 clocks start to done (was N + 6) |
| Program RAM without output register; bank rule right after it | Program RAM with output register (IF2), bank rule in DEC1-DEC2 | v1's IF stage was SRAM access + 14 gates, its longest path | 6 gates worst |
| Bypass in EX: 3-way priority mux after 3 row compares | Forwarding in RD2 (d = 3, 4, 5), OP (2), EX (1); compares one stage early | Keeps EX to a 2:1 mux + the lane mux | EX loop 5 gates (v1: 13) |
| `ff_base` compared with each row every instruction | 3 x 32-bit tables loaded from `cfg_ff_base` while idle | A 32:1 lookup is shallower than a 10-bit comparator | `cfg_ff_base` must be set a clock before start (asserted) |
| 32-bit `cycles + 1` at EDGE | next value precomputed a byte per clock | EDGEs are at least 10 clocks apart | off the critical path |

## 4. Element by element

The whole tile:

![v2 pipeline block diagram](../../img/v2_pipeline.svg)

A short program, clock by clock, and where each read of row 20 gets its value:

![v2 pipeline timing](../../img/v2_timing.svg)

(Drawn by `docs/scripts/draw_v2_pipeline.py` and `docs/scripts/draw_timing.py --tile v2`.)

### 4.1 The stages

| Stage | Holds | Does |
|---|---|---|
| PC | `pc`, `pc_last` | program SRAM address |
| IF1 | program SRAM array | the SRAM access, nothing else |
| IF2 | program SRAM output register | decode the opcode; EDGE or the last word stops fetch and squashes IF1 and PC |
| DEC1 | `dec1_*` | bank rule part 1: look up the 5 row fields in the `ff_base` tables; bank check |
| DEC2 | `dec2_*` | bank rule part 2: combine, flip `addr[0]` of flip-flop rows; drive the 4 bank addresses |
| RD1 | bank SRAM arrays | the access; row compares for RD2's forwarding |
| RD2 | bank SRAM output registers | forward results 3, 4, 5 slots old; compare for OP |
| OP | `op_*` | forward the result 2 slots old; compare for EX |
| EX | `ex_*`, 4 truth-table copies | forward the result 1 slot old; 64 16-to-1 muxes |
| WB | `wb_*`, `wb1_*`, `wb2_*` | write `y` into bank `dst[2:1]`; EDGE ends the run |

**Why this many.** Each SRAM access has a stage of its own, and its output register another: on an
ASIC the SRAM's access time is then the only thing in its clock, and the logic after it starts from
a register. The rest were split where a path measured long (section 5). The stages in front of EX
cost nothing per instruction: they hold instructions that are not waiting for anything.

**Why not more.** After the split, the longest path between registers is 6 gates, and the loop that
cannot be split without stalling is 5 (section 4.4). More stages would add drain clocks and
forwarding paths without shortening the clock.

### 4.2 The banks and the compiler

**What.** `g_bank[0..3]`: four `lanesim_sdp_ram` instances, 256 x 64, output register on. A row's
physical address (after the bank rule) splits into bank `phys[2:1]` and offset
`{phys[9:3], phys[0]}`. Bank *k*'s read port serves source *k*; its write port takes WB's result
when `dst` is in bank *k*. The two rows of a flip-flop pair differ only in bit 0, so they share a
bank, and the bank rule (which flips only bit 0) never moves a row between banks: v0 runs the same
program unchanged, which keeps v0 as the reference.

**The compiler** (`lsc --banks 4`, `compiler/lanesim/compile.py`, `assign_banks`):

1. Build the graph of rows read together: an edge between two rows (or flip-flop pairs) whenever
   one LUT reads both.
2. Colour it with 4 colours (DSatur: most-constrained row first).
3. Where that fails, or a LUT reads both rows of one pair, the LUT reads a copy instead: a
   1-input copy LUT into a fresh row of a free bank, shared by every LUT that needs that net there.
4. Lay rows out bank by bank above the 8 constant rows; flip-flop pairs start at a multiple of 8, so
   pair *m* is in bank *m* mod 4.
5. Put each LUT's inputs in the slots of their banks (a constant input reads the free slot's
   constant row) and permute the truth table to match.

`lsc` checks every program twice: every source in its bank, and the program against the netlist on
random inputs. `make fuzz-banks` runs 300 random netlists through it.

**What it costs.** Accumulator: 2 copies (36 to 38 instructions). Random netlists: 5.7% of
instructions. A LUT outside its bank still runs; the tile sets `error`, and its result is undefined.

### 4.3 Forwarding

A LUT writes its row at the end of WB, 9 clocks after it issued. One issued *d* slots later latches
its read address at the end of DEC2, *d* + 4 clocks after the writer issued, so it gets the value
from the RAM only if *d* >= 6. For *d* = 1 to 5 the value is picked up on the way: the reader's
operand passes RD2, OP and EX, and in each the writer is in WB or just behind it.

| d | reader in | writer in | compare made in |
|---|---|---|---|
| 1 | EX | WB | OP (writer in EX) |
| 2 | OP | WB | RD2 (writer in EX) |
| 3 | RD2 | WB | RD1 (writer in EX) |
| 4 | RD2 | WB+1 | RD1 (writer in WB) |
| 5 | RD2 | WB+2 | RD1 (writer in WB+1) |

Each stage overrides what the one before chose, and later stages see younger writers, so the
youngest write wins without a priority encoder across stages. The compares (two 10-bit rows) are
made a stage early and registered, so each forwarding mux has a registered select.

`FWD` has one bit per path. `make mutant-lockstep-v2` switches each off in turn; `tile_v2_sva`
works out independently (from its own history of the last 5 writes) when a missing path would have
been needed, and flags it.

### 4.4 The loop that sets the clock

```
wb_y --> 2:1 mux (select registered in OP) --> 16:1 mux (select = the 4 operand bits) --> wb_y
```

5 gates. A dependent instruction can issue the clock right after its producer only if this fits in
one clock. Splitting it (say, the 16:1 mux in two halves over two stages) would make the result 2
clocks away, and every instruction that reads the one just before it would wait. Which is exactly
the point made in the question: the stages between EX and WB are the ones that cost cycles, and
v2 has none. (A compiled design rarely needs the shortest distance: `lsc --banks 4 --latency 6`
schedules the accumulator with 0 NOPs, so v2 with no forwarding at all would run it. Random
programs need every path, and the tests use them.)

### 4.5 EDGE and the run length

As in v1: EDGE flows down to WB, so every LUT before it has been written when the bank flips; IF2
stops fetching and squashes the two slots behind it. A run of N instructions keeps the tile busy
N + 9 clocks (asserted: `a_run_length`).

### 4.6 The host port

Unchanged from v1: reads answer 2 clocks after `row_re`. While idle, every bank reads the host's
offset and the answer is picked by the row's bank, registered alongside. Writes go to the row's
bank. `cfg_ff_base` must be stable from a clock before start until done (the tables load while
idle; asserted).

## 5. Where to split: logic depth, measured

`make depth` (`bench/depth.py`) maps v1 and v2 to 2-input gates and 2:1 muxes with Yosys, puts a
register-bounded stand-in in place of every SRAM, and counts the gates on the longest path into
every register (every gate 1, inverters 0). A path that starts at an SRAM array with no output
register is shown as "SRAM + n". Paths from the host inputs are counted separately: in a chip the
host side would be registered too.

| Path | v1 | v2 first cut | v2 |
|---|---:|---:|---:|
| program SRAM array to the bank-rule result | SRAM + 14 | (output register) 0 | 0 |
| bank rule (`addr >= ff_base`, flip `addr[0]`) | (in the above) | 14 | 5, then 5 |
| EX loop: result to next result | 13 | 5 | 5 |
| row compares for forwarding | (in EX) | 6 | 6 |
| fetch: `pc`, `fetching`, `kill` | 7 | 7 | 6 |
| cycle counter | 9 | 9 | 6 |
| **worst, register to register** | **13, and SRAM + 14** | **14** | **6** |

The first cut of v2 (commit "Add v2") moved the problem: the 10-bit `ff_base` compare became the
longest path. Splitting the bank rule over DEC1 and DEC2, turning the compare into table lookups,
precomputing `pc_last` and the counter, and setting `error` from registered flags brought every
path to 6 gates or fewer.

**What these numbers are not.** Unit delay ignores gate sizes, wire load and fan-out (the truth
table drives 16 lanes per copy; the RD2 muxes drive 64 bits each), and the SRAM access time is not
a number of gates. On an ASIC, v2's clock is likely set by the SRAM macro: a 256 x 64 bank is a
smaller, faster macro than v1's 1,024 x 64 copies, which helps further. All of this needs a real
library and place-and-route to turn into nanoseconds (section 9).

### 5.1 How much faster: an estimate from the longest path

Without place-and-route there is no measured clock, but the gate counts give an estimate. Model a
clock period as (gates on the longest path + 3) gate delays, the 3 being the flip-flop's
clock-to-out and setup, plus the SRAM access time S (in gate delays) on any path that starts at an
unregistered SRAM output:

| | v1 | v2 | v2 clock / v1 clock |
|---|---|---|---:|
| Logic only | 13 + 3 = 16 | 6 + 3 = 9 | **1.8x** |
| With v1's program SRAM in its path (S = 10) | S + 14 + 3 = 27 | max(S + 3, 9) = 13 | 2.1x |
| S = 20 (a slow SRAM) | 37 | 23 | 1.6x |

So about **1.8x**, in a range of 1.6x to 2.1x depending on the SRAM. (v2's SRAM stages hold
nothing but the access; v2's banks are 256 rows, which are faster than v1's 1,024, so this is if
anything low.)

**What that is per simulated cycle.** The extra stages cost 4 clocks of drain once per run, that
is once per simulated clock cycle of the design (every EDGE), not once per test. They go to zero
relative to the program length N: what stays is the bank copies (2 on the accumulator, 5.7% on
random netlists).

| Program | v1 clocks per cycle | v2 clocks per cycle | v2 time / v1 time at 1.8x clock |
|---|---:|---:|---:|
| accumulator, N = 36 (38 on v2) | 42 | 48 | 1.58x faster |
| accumulator with host I/O | 66 | 72 | 1.65x faster |
| N = 400, 5.7% copies | 406 | 433 | 1.69x faster |
| N = 4,000, 5.7% copies | 4,006 | 4,238 | 1.70x faster |

The drain could also be hidden completely by letting the next cycle's fetch start while the
previous EDGE drains (the next cycle's flip-flop reads would need the bank flipped per instruction
instead of at WB); that only pays when the host does not write inputs between cycles.

### 5.2 Why the tile has more LUTs and flip-flops

**Why the tile itself has more LUTs and flip-flops.** The design's program is the same apart from
the bank copies; what grows is the tile's hardware. Deeper stages mean every bit in flight sits in
one more register per stage (the 4 x 64-bit operands in OP and EX are 512 of the 801 extra
flip-flops; the `ff_base` tables 96, the precomputed counter about 60), and forwarding at three
stages instead of one adds two layers of 2:1 muxes on 256 bits (most of the 511 extra LUTs). On
an FPGA that is the price of the shorter paths. On an ASIC it is small next to what banking saves:
192 Kbit of SRAM, where one flip-flop is roughly the area of 5 to 10 SRAM bits, so 800 flip-flops
cost about 4,000 to 8,000 bits' worth.

## 6. Decision log

| Decision | Alternatives | Why this one |
|---|---|---|
| Bank the state memory 4 ways, source k from bank k | 4 copies (v1); 1 copy with 4 staggered reads; a 4-read-port memory | Only banking gives 1 instruction per clock from 1R1W RAMs with a quarter of the bits (section 2) |
| Bank = `addr[2:1]` | `addr[1:0]`; high address bits | Keeps a flip-flop pair in one bank and leaves v0's bank rule and `ff_base` unchanged, so v0 is still the reference |
| Constraint on the program, enforced by the compiler | Hardware that serializes bank conflicts | No stalls, no conflict logic; the compiler already places every row |
| Copies when colouring fails | Recompute the value; reorder LUTs | A copy is one instruction and never fails |
| Forward in RD2, OP and EX, compares one stage early | Everything in EX (as v1) | Keeps EX at 2:1 + 16:1; v1's EX was 13 gates |
| Tables for the `ff_base` compare | A comparator in DEC1 | 14 gates; the tables cost 96 flip-flops |
| Keep v1 unchanged | Replace it | v1 is still the right tile when RAM is cheap and the clock is set by something else; the testbench runs both |

## 7. Measurements

| Quantity | Value | Where it comes from |
|---|---:|---|
| Lockstep, v2 vs v0: row reads compared, 5 seeds x 400 programs x 4 runs | about 5.9 million, 0 mismatches | `make lockstep-v2 PROGS=400 SEED=1..5` |
| Forwarding mutants caught (each of 5 paths off, and all off) | 6 of 6 | `make mutant-lockstep-v2` |
| Instruction-level UVM on v2 | 9 of 9, coverage 100% in `isa_closure_test` | `make isa-regress-v2` |
| Forwarding off, UVM: `isa_bypass_test` / `isa_hazard_test` mismatches | 204 / 4,827 | `make mutant-demo-v2` |
| Instruction-level UVM on v1, with the bank-legal directed tests | 9 of 9, 100% | `make isa-regress` |
| Design-level tests on v2 (accumulator compiled with `--banks 4`) | 5 of 5, 0 mismatches | `make regress TILE=v2` |
| Planted design bug on v2 | caught in 26 lanes, 0 tile mismatches | `make bug-demo TILE=v2` |
| Bank allocator fuzz: random netlists | 300, 0 failures, 5.7% copies | `make fuzz-banks` |
| Clocks per run of N instructions | N + 10 (busy N + 9, asserted) | `tile_v2_sva`, `a_run_length` |
| Accumulator, clocks per simulated cycle, v2 / v1 | 48 / 42 running, 72 / 66 with host I/O | `[CLOCKS]` line in the regress logs |
| Random programs, clocks per instruction start to done, v2 / v1 / v0 | 1.26 / 1.14 / 1.03 | `make lockstep-v2`, `make lockstep` |
| Longest path between registers, v2 / v1 (gates, unit delay) | 6 / 13 (v1 also SRAM + 14) | `make depth` |
| v2 resources (Yosys, xc7) | 2,047 LUT, 1,554 FF, 4 RAMB36 + 5 RAMB18, 47 SRL | `make synth` |
| v1 resources | 1,536 LUT, 753 FF, 8 RAMB36 + 5 RAMB18, 10 SRL | `make synth` |

## 8. Limitations and risks

| Limitation | Effect | Plan |
|---|---|---|
| No place-and-route, no ASIC library | The 1.14x the clock has to gain is not shown yet | Section 9 |
| Unit-delay depth | Ignores fan-out: the RD2 muxes and the truth-table copies drive wide buses | Timing on a real flow will say whether RD2 needs its own copies of the selects |
| The bank rule is the compiler's job | A program written by hand can break it; the tile only flags `error` | `lsc` checks every program; `tile_v2_sva` checks the flag goes up |
| FPGA block RAM granularity | 4x fewer bits but only 2x fewer RAMB36 (a 256-row bank half-fills one) | On an ASIC the macros are sized to fit; on an FPGA, put two tiles' banks in one RAMB36 |
| Twice the flip-flops | 1,554 vs 753, mostly operand registers (4 x 64 bits per stage) | Fine on an FPGA; on an ASIC compare against the SRAM area saved |
| `cfg_ff_base` must be set a clock before start | A host that changes it with start would run with stale tables | Asserted (`a_ff_base_stable`); documented on the port |

## 9. Next steps

1. **Timing, both tiles.** Place and route v1 and v2 on an Artix-7 (and, if a library is at hand, an
   ASIC flow with SRAM macros). Is v2's clock at least 1.14x v1's? Is the SRAM access now the
   critical path, as section 5 predicts?
2. **Cut host I/O.** Still 24 of 72 clocks per simulated cycle on the accumulator.
3. **Two tiles per RAMB36 on the FPGA**, so the 4x saving in bits shows up in blocks too.

## 10. Reproduce every number

```bash
make lockstep-v2 PROGS=400 SEED=1      # ... SEED=5
make mutant-lockstep-v2
make isa-regress-v2
make mutant-demo-v2
make isa-regress
make regress TILE=v2
make bug-demo TILE=v2
make fuzz-banks
make synth
make depth
python3 compiler/lsc.py --top acc_checked --out build/x --banks 4 --latency 6 bench/designs/acc/acc.v bench/designs/acc/acc_checked.v
```

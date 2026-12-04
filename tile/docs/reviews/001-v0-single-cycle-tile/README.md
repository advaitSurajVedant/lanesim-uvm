# Design review 001: v0, the single-cycle tile

| | |
|---|---|
| **Version** | v0: `uvm/ref/lanesim_tile_v0.sv`, compiler `lsc`, UVM testbench |
| **Commits reviewed** | `fdf65a3` to `cfb577f` (the first 8 commits) |
| **Date** | 2026-10-27 |
| **Status** | Works in simulation: 5 of 5 UVM tests pass, 64 of 64 lanes, 0 mismatches. Not yet built for an FPGA. |
| **Previous review** | None. The baseline is the plan's tile spec ([1]); the tutorial ([2]) explains the ideas from scratch. |
| **Next review** | 002: pipelining the tile around block RAM |
| **Figures drawn from the compiled program** | [generated/acc_checked.md](generated/acc_checked.md) (`make docs`) |

Diagrams are Mermaid blocks, which GitHub draws in place ([12]); bit fields and memory layouts
are plain text.

## Contents

1. [Summary](#1-summary)
2. [What changed from the plan](#2-what-changed-from-the-plan)
3. [The whole flow in one picture](#3-the-whole-flow-in-one-picture)
4. [Element by element](#4-element-by-element)
   1. [Lanes: 64 tests in one row](#41-lanes-64-tests-in-one-row)
   2. [The LUT instruction](#42-the-lut-instruction)
   3. [Flip-flops: two rows and a bank bit](#43-flip-flops-two-rows-and-a-bank-bit)
   4. [The tile datapath](#44-the-tile-datapath)
   5. [Control: one simulated cycle](#45-control-one-simulated-cycle)
   6. [The host port and what a simulated cycle costs](#46-the-host-port-and-what-a-simulated-cycle-costs)
   7. [The compiler](#47-the-compiler)
   8. [Verification](#48-verification)
5. [Decision log](#5-decision-log)
6. [Measurements](#6-measurements)
7. [Limitations and risks](#7-limitations-and-risks)
8. [Next steps](#8-next-steps)
9. [Reproduce every number](#9-reproduce-every-number)
10. [References](#10-references)

---

## 1. Summary

- **What v0 is.** A processor that runs a compiled Verilog design as a list of 4-input LUT
  instructions, one per clock, on 64 tests at once. Bit *i* of every memory row belongs to test *i*.
- **What it proves.** The instruction set, the compiler, the flip-flop bank trick and the
  checking flow are correct from end to end. On the accumulator, 85,760 lane-cycles were checked
  against Verilator with 0 mismatches. A planted design bug and a planted program fault were both
  caught.
- **What it costs.** The accumulator with its checks compiles to **36 instructions**. With the
  host's input and output traffic, one simulated clock cycle takes **about 61 tile clocks** for
  all 64 tests.
- **What it is not.** It isn't fast, and it isn't FPGA-ready: its memories read asynchronously, so
  on an FPGA they would become LUT RAM, not block RAM.
- **Decision.** Keep the instruction set and the host port. Rebuild the inside as a pipeline
  around block RAM (review 002), and use v0 as the reference it must match.

## 2. What changed from the plan

This is the first version, so the comparison is with the tile spec in the plan ([1]). v0
deliberately builds the smallest correct subset of that spec.

| Plan (tile spec) | v0 | Why |
|---|---|---|
| 6-stage pipeline: PC, IF, DEC, RD, EX, WB | Single cycle, no pipeline | Get the semantics right first, with no hazards to reason about. v0 becomes the golden reference for v1. |
| State in 4 block RAM copies, synchronous reads | One array with 4 asynchronous read ports | Fine in simulation. Moving to block RAM is what forces the pipeline (§4.4). |
| Bypass for results 1 to 3 instructions old | None needed | A result is written before the next instruction reads it. |
| LUT, EDGE, NOP, SEND, RECV, TRACE | LUT, EDGE, NOP; opcodes 3 to 5 reserved | One tile needs no SEND and RECV. TRACE can wait until there are waveforms to debug. |
| 75-bit encoding, 11-bit row fields `{nb, addr}` | **Same** | The contract between the compiler and the tile is fixed now and carries into v1. |
| Bank rule `phys = {addr[9:1], addr[0] ^ (in_ff & (bank ^ nb))}` | **Same** | |
| EDGE drains the pipeline: about 7 clocks plus input rows | EDGE takes 1 clock, then the host does its I/O | Nothing to drain. |
| 8 tiles on an Arty A7, with a stimulus engine and sequencer | 1 tile; the UVM driver plays the host | Every lane can be checked against RTL before any hardware exists. |
| FORCE as a LUT with table `0xE2E2` | Not yet | Needs only compiler support; no hardware change. |
| Verification: golden model, per-instruction tests, hazard tests, random programs, whole designs, board | Whole designs (the accumulator) against RTL, compiler self-check, assertions | The rest is in [Next steps](#8-next-steps). |

## 3. The whole flow in one picture

```mermaid
flowchart LR
  subgraph compile["Compile: once per design"]
    rtl["bench/designs/acc/<br/>acc.v + acc_checked.v"] --> yosys["Yosys + ABC<br/>4-input LUTs and D flip-flops"]
    yosys --> lsc["lsc compiler<br/>rows, levels, program"]
    lsc --> outs["build/acc/<br/>prog.hex, map, ref_lanes.sv"]
  end
  subgraph run["Run: every simulated clock cycle"]
    seq["UVM sequences<br/>64 lane tests"] --> drv["driver"]
    drv -->|"6 input rows"| tile["lanesim_tile_v0<br/>36 instructions"]
    drv -->|"64 input vectors"| refs["ref_lanes<br/>64 copies of acc_checked"]
    tile -->|"8 output rows"| sb["scoreboard<br/>every lane, every cycle"]
    refs -->|"64 output vectors"| sb
  end
  outs --> tile
  outs --> refs
```

One simulated clock cycle of the design, for all 64 tests:

```
host:  write 6 input rows        bit i of each row = lane i's value of rst, en, in[0..3]
tile:  run 36 instructions       the same program for every lane, one instruction per clock
host:  read 8 output rows        bit i = lane i's sum[0..3], carry, fail[0..2]
```

## 4. Element by element

Each element below gets the same four parts: **what** it is, **how** it works, **why** it is
built this way, and what it **costs**.

### 4.1 Lanes: 64 tests in one row

**What.** The state memory has 1,024 rows of 64 bits. A row holds one signal bit of the design,
and bit *i* of every row belongs to test *i* (lane *i*).

**How.**

```
                    lane 63 ... lane 2  lane 1  lane 0        64 tests, side by side
row 2   rst            0          0       1       0
row 3   en             1          1       0       1
row 4   in[0]          1          0       1       1
...
one instruction:   row[dst][i] = tt[ { row[s3][i], row[s2][i], row[s1][i], row[s0][i] } ]   for i = 0..63
```

**Why.** All 64 tests run the *same design*, so they run the *same program*; only the data
differs. That's SIMD with no divergence: no lane ever wants a different instruction. Packing
test patterns into machine-word bits is an old idea. IBM's HSS simulated 16 or 32 patterns per
machine word ([5]), and fault simulators do the same, one pattern per bit ([6]). Simulating logic
on a dedicated processor goes back to IBM's Yorktown Simulation Engine ([7]). Recent work runs RTL
simulation on FPGA cores and GPUs, including many stimuli at once ([8]). LaneSim builds the
word-wide datapath in hardware.

**Cost.** Every lane runs the same number of cycles; a lane can't stop early. Memories inside the
design are hard, because each lane would need its own address (the plan's phase 2, [1]).

### 4.2 The LUT instruction

**What.** One instruction is one 4-input lookup table, applied in every lane.

```
 74   71 70            55 54     44 43     33 32     22 21     11 10      0
+-------+----------------+---------+---------+---------+---------+---------+
|  op   |   tt (table)   |  src3   |  src2   |  src1   |  src0   |   dst   |
+-------+----------------+---------+---------+---------+---------+---------+
    4           16           11        11        11        11        11       = 75 bits
                     each row field = {nb, addr[9:0]}
op: 0 NOP, 1 LUT, 2 EDGE, 3-5 reserved (TRACE, SEND, RECV)
```

**How, on a real instruction.** Instruction 0 of the accumulator computes the next value of
`sum[0]`:

```
LUT  tt = 0x0708   src0 = in[0]  src1 = en  src2 = rst  src3 = sum[0]   ->  28n (next sum[0])

k = {sum[0], rst, en, in[0]}          bit k of tt is the output

tt = 0x0708       0000        0111          0000        1000      (bits 15..0)
k                15..12      11..8          7..4        3..0
sum[0], rst       1, 1        1, 0          0, 1        0, 0
meaning          reset: 0    holds 1,       reset: 0    stays 0,
                             0 if en&in[0]              1 if en&in[0]

=> next sum[0] = rst ? 0 : (en ? sum[0] ^ in[0] : sum[0])

lane 5 (in = 5, en = 1, rst = 0, sum[0] = 0):  k = 0b0011 = 3  ->  tt[3] = 1
```

Unused sources point at row 0, which is all zeros. A copy is just `tt = 0xAAAA` (`y = src0`).

**Why 4 inputs.** ABC maps any logic into LUTs of at most K inputs (Yosys `abc -lut 4`, [3], [4]).
At K = 4 the truth table is 16 bits and fits in the instruction word, and the tile needs 4 read
ports. Each extra input doubles the table and adds a read port: K = 6 needs a 64-bit table and 6
ports. The plan's LUT-K sweep ([1]) is where that trade-off was measured.

**Cost.** A design with wide logic turns into many small LUTs, plus the wires between them as rows.

### 4.3 Flip-flops: two rows and a bank bit

**What.** Every flip-flop gets a *pair* of rows, one for its current value and one for its next
value. A 1-bit register `bank` decides which row of each pair is which.

**How.**

```
phys_row = { addr[9:1],  addr[0] ^ ( (addr >= ff_base) & (bank ^ nb) ) }

  reads of a flip-flop use nb = 0   -> the current value
  the LUT that computes its D uses nb = 1   -> the next value
  EDGE flips bank                   -> every next value becomes current, with no copying
```

| `sum[0]` lives in rows 28/29 | `bank` | read `{nb=0, 28}` | write `{nb=1, 28}` |
|---|---|---|---|
| cycle *n* | 0 | row 28 | row 29 |
| after EDGE, cycle *n+1* | 1 | row 29 | row 28 |

The program never changes between cycles. Only `bank` does.

**Why.** In real hardware all flip-flops update at the same instant, but the tile computes one LUT
at a time. If `next sum[0]` overwrote `sum[0]` straight away, the later instructions that read
`sum[0]` in the same cycle (instructions 2, 7, 8, 10 and 14) would see the new value. Two rows keep
old and new apart. Flipping one bit then updates *every* flip-flop in one instruction.

**Cost.** Two rows per flip-flop, and flip-flop rows must sit in pairs from an even `ff_base`. One
subtle point: outputs that live in flip-flop rows must be read *after* EDGE with `nb` flipped, to
get the value the testbench would see at the clock edge. The compiler writes those read fields
into the map ([isa.md](../../isa.md)).

The alternative is to copy each D row into its Q row at the end of every cycle. That costs one
instruction per flip-flop: 15 more here, so 51 instructions instead of 36 (+42%).

**Row layout of the accumulator** (full map in [generated/acc_checked.md](generated/acc_checked.md#row-map)):

```
row   0        1        2 ... 7          8 ... 27                    28 ... 57                     1023
     [ 0s ]  [ 1s ]  [ inputs ]  [ LUT results: wires, carry, fail ]  [ 15 flip-flop pairs ]  [ unused ... ]
                                                                     ff_base = 28                 58 used
```

### 4.4 The tile datapath

**What.** `uvm/ref/lanesim_tile_v0.sv` is 134 lines. Here is everything that happens in one clock
while it runs:

```mermaid
flowchart LR
  pc["pc"] --> pm["program memory<br/>1,024 x 75 bits"]
  pm --> ir["ir<br/>op, tt, src0-3, dst"]
  ir --> br["bank rule x 5<br/>(4 sources, 1 destination)"]
  bank["bank register"] --> br
  ffb["cfg_ff_base"] --> br
  br -->|"4 read rows"| sm["state memory<br/>1,024 rows x 64 bits<br/>4 read ports, 1 write port"]
  sm -->|"a0, a1, a2, a3<br/>64 bits each"| lb["lane bank<br/>64 x 16-to-1 mux"]
  ir -->|"tt, 16 bits"| lb
  lb -->|"y, 64 bits"| wm["write mux<br/>busy: program<br/>idle: host"]
  br -->|"dst row"| wm
  host["host port<br/>row_we, row_addr, row_wdata"] --> wm
  wm --> sm
  sm -->|"row_rdata"| hr["host reads"]
  ctl["control<br/>pc + 1, EDGE, done, error"] -.-> pc
  ctl -.->|"EDGE flips"| bank
  ir -.->|"op"| ctl
```

Solid arrows carry data; dashed arrows are control.

**How.** The whole execute stage is three lines:

```systemverilog
for (int i = 0; i < LANES; i++) begin
  y[i] = ir.tt[{a3[i], a2[i], a1[i], a0[i]}];   // one 16-to-1 mux per lane, all sharing tt
end
```

**Why.** It's the most direct statement of the instruction set: one instruction per clock and no
state other than `pc`, `bank` and the memories. That makes it easy to check against the spec,
and it's the reference model a pipelined tile is compared with.

**Cost.** The whole path is in one clock: program read, decode, bank rule, a 4-way state read, a
16-to-1 mux, then the write. Both memories read asynchronously. On an AMD 7-series FPGA that
means distributed (LUT) RAM, which reads asynchronously ([9]); block RAM only reads on a clock
edge ([10]). Four read ports plus the host's read port would mean five copies of a 64 Kbit
memory in LUT RAM. That works, but it is the wrong resource. Fixing it is review 002.

### 4.5 Control: one simulated cycle

```mermaid
flowchart LR
  rst(["reset"]) --> idle["IDLE<br/>the host may write<br/>the program and rows"]
  idle -->|"start: pc = 0"| run["RUN<br/>one instruction<br/>per clock"]
  run -->|"LUT or NOP: pc + 1"| run
  run -->|"EDGE: flip bank,<br/>pulse done, cycles + 1"| idle
  run -->|"end of program memory<br/>without EDGE: error, done"| idle
```

**Why.** With `start` and `done`, whoever drives the tile sets the pace: today the UVM driver,
later a stimulus engine on the FPGA. Running off the end of program memory stops the tile instead of
wrapping, so a missing EDGE shows up as an error and can't hang the run. An unknown opcode sets
the sticky `error` flag.

### 4.6 The host port and what a simulated cycle costs

```mermaid
sequenceDiagram
  participant H as Host (UVM driver)
  participant T as Tile
  Note over H,T: Once: load 36 instructions and 32 init rows
  loop every simulated clock cycle
    H->>T: write 6 input rows (2 clocks each)
    H->>T: start
    Note over T: 36 instructions, one per clock, all 64 lanes at once
    T-->>H: done (EDGE has flipped the bank)
    H->>T: read 8 output rows (1 clock each)
  end
```

Measured: `acc_random_test` ran 500 simulated cycles in 30,600 tile clocks, which is **about 61
clocks per simulated cycle** after the one-time load.

```mermaid
pie showData
  title Tile clocks per simulated cycle, about 61
  "running the 36 instructions" : 36
  "writing 6 input rows" : 12
  "reading 8 output rows" : 8
  "start and end-of-cycle handshake" : 5
```

So **59% of the clocks run the design**; the rest is I/O through a port that moves one row per
clock and can't work while the tile runs. That's acceptable for a first version. It's also the
second-biggest thing to fix after the memories ([Next steps](#8-next-steps)).

**Why this port.** Rows go in and out through the same `{nb, addr}` fields the instructions use,
so the host needs nothing but the compiler's map. Because the testbench only talks to this port,
a v1 tile with the same port can be dropped into the same testbench.

### 4.7 The compiler

```mermaid
flowchart TB
  v["Verilog<br/>acc.v, acc_checked.v"] --> s1
  subgraph ys["1. Yosys: netlist.py writes and runs synth.ys"]
    s1["read_verilog -sv<br/>hierarchy -check"] --> s2["synth -flatten"]
    s2 --> s3["async2sync, dffunmap<br/>only plain D flip-flops remain"]
    s3 --> s4["abc -lut 4<br/>all logic as 4-input LUTs"]
    s4 --> s5["opt_clean -purge<br/>write_json"]
  end
  s5 --> ld["2. load<br/>LUTs, rising-edge flip-flops, start values;<br/>any other cell is an error"]
  ld --> hm["3. homes<br/>a row for every net,<br/>a row pair for every flip-flop"]
  hm --> cp["4. copies<br/>a LUT aaaa for each flip-flop<br/>whose D is not a LUT output"]
  cp --> lv["5. levels<br/>Kahn's algorithm,<br/>which also finds loops"]
  lv --> em["6. emit<br/>prog.hex, prog.lst, map.json, program.json,<br/>design_map_pkg.sv, ref_lanes.sv"]
  em --> ck["7. self-check<br/>tile model vs netlist model,<br/>200 random cycles x 64 lanes"]
```

What it produced, for the accumulator alone and with its checks:

| | `acc` (the design) | `acc_checked` (design + 3 checks) |
|---|---:|---:|
| LUTs | 10 | 24 |
| Copies | 0 | 11 |
| Flip-flops | 4 | 15 |
| Levels | 3 | 3 |
| **Instructions per simulated cycle** | **11** | **36** |
| Rows used | 22 | 58 |

**The checks cost more than the design.** 25 of the 36 instructions (69%) are the three
built-in checks and the registers that remember last cycle's values (`old_sum`, `old_in`,
`was_rst`, `was_en`, `valid`). Every copy belongs to those registers. Their next value comes
straight from an input, a constant or another flip-flop, with no LUT in between.

**Why.**

- *Yosys and ABC* ([3], [4]) are the standard open-source way to get a LUT netlist. Writing a
  synthesizer is not the project.
- *Levels.* Emitting level by level guarantees that every LUT runs after the LUTs it reads. It
  also gives a pipelined tile what it needs: LUTs in one level never read each other
  ([generated figures: work in each level](generated/acc_checked.md#work-in-each-level)).
- *Self-check before RTL.* `TileModel` (the tile in Python) and `NetlistModel` (the Yosys
  netlist in Python) run the same random inputs. A wrong row, pair, copy or level fails here,
  in under a second, before Verilator compiles anything.
- *Python.* It is quick to change while the instruction set is still settling. The compile step
  takes 3 ms; Yosys takes 0.4 to 0.8 s.

**Cost.** `async2sync` turns asynchronous resets into synchronous ones. That matches a cycle-based
simulator, but it is not identical to the RTL if a reset is released between clock edges. X and Z
become 0, and flip-flops without a start value start at 0. Only one clock and rising-edge
flip-flops are supported, and memories are not.

### 4.8 Verification

Three independent nets, each catching a different kind of mistake, plus assertions on the
tile itself:

```mermaid
flowchart LR
  src["Verilog"] --> ys["Yosys"] --> nl["LUT netlist"] --> lsc["lsc"] --> prog["program"]
  nl -.-|"1. self-check: NetlistModel vs TileModel,<br/>200 cycles x 64 lanes"| prog
  prog --> tile["tile, 64 lanes"]
  src --> refs["64 RTL copies<br/>in Verilator"]
  tile --> sb{{"2. scoreboard<br/>tile vs RTL, every lane, every cycle"}}
  refs --> sb
  tile --> fail["3a. fail[2:0] rows:<br/>the design's checks, on the tile"]
  refs --> asva["3b. acc_sva:<br/>the same rules as SVA"]
  tsva["tile_sva:<br/>10 assertions"] -.-> tile
```

| Net | Catches | Example |
|---|---|---|
| 1. Compiler self-check | the compiler built a wrong program | a LUT reading the wrong row |
| 2. Scoreboard | the tile, or its program, disagrees with the RTL | `make fault-demo`: one flipped table bit |
| 3. `fail*` outputs and `acc_sva` | the *design* is wrong (the tile faithfully runs a buggy design) | `make bug-demo`: reset ignored when `en = 0` |
| `tile_sva` | the host or compiler broke a rule the tile relies on | a LUT writing a flip-flop row with `nb = 0` |

**Assertions.**

| `tile_sva` (bound to every tile) | `acc_sva` (bound to every `acc` copy) |
|---|---|
| `start` only while idle | reset clears `sum` |
| no host writes while busy | an enabled cycle adds `in` |
| EDGE ends the run, flips `bank`, pulses `done` | a disabled cycle holds `sum` |
| `bank` changes only on EDGE | `carry` is bit 4 of `sum + in` |
| `done` is a one-clock pulse | covers: overflow, reset while disabled, wrap to 0 |
| flip-flop writes use `nb = 1`; `ff_base` is even | |
| no `error`; every run finishes within program memory | |

**The tests.** A UVM test fills all 64 lanes with *lane tests*. Each lane has its own stimulus
and seed, so one simulation is a batch of 64 tests ([testbench.md](../../testbench.md)).

| Test | Cycles | Lanes | Result |
|---|---:|---|---|
| `acc_smoke_test` | 40 | every lane counts up by 1 | PASS 64/64 |
| `acc_random_test` | 500 | 64 random seeds | PASS 64/64 |
| `acc_mixed_test` | 300 | 8 kinds x 8 lanes: random, overflow, hold, reset, count, walk, max, idle | PASS 64/64 |
| `acc_corner_test` | 200 | overflow, max, walk, idle | PASS 64/64 |
| `acc_reset_test` | 300 | frequent resets alternating with long holds | PASS 64/64 |

**The planted bug** (`bench/designs/acc_bug`: the reset sits inside `if (en)`, so `rst` is ignored
while `en = 0`). `acc_mixed_test`, with lane kinds in groups of 8 from lane 0:

```
lane   0       8       16      24      32      40      48      56    63
kind   random  overflw hold    reset   count   walk    max     idle
       ████·███···█·██·████████████████································    █ = bug caught (26 lanes)
```

The tile matched the buggy RTL perfectly (0 mismatches), which is correct: it runs whatever
design it is given. The design checks fired 307 times and `acc_sva` 307 times. The first catch
came at cycle 4. **Which lanes caught it is itself information:** the count, walk, max and idle
lanes never assert `rst` while `en = 0`, so they can't see this bug. Mixing stimulus kinds across
lanes is what makes one run cover them all.

**The planted fault** (`make fault-demo`: bit 4 of instruction 34's table, the `carry` LUT,
flipped from `00b2` to `00a2`):

```
       ████████████████████████████████················████████········    █ = fault caught (40 lanes)
```

2,151 mismatches, all found by the scoreboard. The design checks stayed silent because they
don't look at `carry`. The count lanes always add 1, so `in[3]` is never 1 and they never reach
that table entry.

## 5. Decision log

| Decision | Chosen | Alternatives | Why | Revisit when |
|---|---|---|---|---|
| Parallelism | 64 tests as bits of a row | One test per core; word-level operations | No divergence; one instruction does 64 tests' work | Designs need per-lane memories |
| Compute instruction | 4-input LUT | Gate-level ops (AND, XOR); 6-input LUT | One instruction for any 4-input function; 16-bit table fits the word | The LUT-K sweep says otherwise for big designs |
| Clock edge | Two rows per flip-flop and a `bank` bit | Copy every D into Q at the edge | EDGE costs 1 instruction, not 1 per flip-flop | Never, so far |
| Tile structure | Single cycle, asynchronous reads | Pipelined from day one | Correctness first; becomes the reference model | Now (review 002) |
| Host interface | Row-at-a-time port, `start`/`done` | Streaming I/O, DMA | Simplest thing the testbench can drive | Host I/O dominates (§4.6) |
| Program order | Level by level | Any topological order | Same-level LUTs are independent: free slack for a pipeline | The scheduler for v1 |
| Copies | One copy LUT per flip-flop not fed by a LUT | Read the other bank directly | Simple and obviously correct | §8, step 4 |
| Checks on the tile | Written as logic (`fail*` outputs) | Only SVA in the reference simulator | The tile itself reports which lanes failed | Checks cost 69% of this program |
| Reference | 64 copies of the RTL in Verilator, compared every cycle | Compare only final results | Pinpoints the lane and cycle of the first difference | Designs too big for 64 copies |
| Tooling | Yosys, Verilator 5, UVM 2017 with `UVM_NO_DPI` ([11]) | Commercial simulators | Free; runs on a Debian PC with no licence | Need for features Verilator lacks |

## 6. Measurements

| Quantity | Value | Where it comes from |
|---|---:|---|
| Instructions per simulated cycle (`acc_checked`) | 36 | `make compile` |
| of which logic / copies / EDGE | 24 / 11 / 1 | `make compile` |
| Rows used | 58 of 1,024 | `make compile` |
| Tile clocks per simulated cycle (with host I/O) | about 61 | `acc_random_test`: 30,600 clocks for 500 cycles |
| Share of clocks running the design | 59% | 36 / 61 |
| Lane-cycles checked against RTL in `make regress` | 85,760 | 1,340 cycles x 64 lanes |
| Mismatches in `make regress` | 0 | |
| Yosys time / compile time | 0.4-0.8 s / 3 ms | `lsc` output |
| UVM testbench build, first time | about 3 min | Verilator, 4 jobs |
| One UVM test run | 0.1-0.7 s | `make regress` |
| NOPs a latency-4 pipeline would need (`acc_checked`, program order) | 0 | [pipeline preview](generated/acc_checked.md#pipeline-preview) |
| NOPs at latency 4, bare `acc` (program order / reordered) | 4 / 1 | same tool on `acc` alone (§9) |

## 7. Limitations and risks

| Limitation | Effect | Plan |
|---|---|---|
| Asynchronous-read memories | Maps to LUT RAM, not block RAM; low clock rate | Review 002: synchronous block RAM, pipelined |
| Never synthesized | No real LUT, flip-flop or Fmax numbers yet | Synthesize v0 for the Arty A7 as the baseline |
| Host I/O: 25 of 61 clocks | Throughput is 41% below what the program alone allows | Overlap input writes with the run; stream outputs |
| One tile, 1,024 rows, 1,024 slots | Fine for the accumulator (5.7% of rows); PicoRV32 needs about 8 tiles ([1]) | SEND/RECV and a partitioner |
| One clock, rising edge, no memories, async reset made sync | Many real designs are out of reach | Compiler work: memories first |
| X and Z become 0; flip-flops start at 0 | A missing reset can go unnoticed. Verilator does the same by default, so the scoreboard won't flag it either. | An optional random start-value mode, per lane |
| Only one design so far | The compiler hasn't seen wide muxes, FSMs or deep logic | Add a counter, an FSM and a small ALU before PicoRV32 |
| The design's checks are logic on the tile | 25 of 36 instructions here | Keep SVA as the main checker; compile only the cheap checks |

## 8. Next steps

In order:

1. **Review 002: pipeline the tile around block RAM.** Same instruction set, same host port, so
   the same testbench runs unchanged. Questions it must answer, with data:
   - Stage split. The plan proposes PC, IF, DEC, RD, EX, WB.
   - Bypass or NOPs. The [pipeline preview](generated/acc_checked.md#pipeline-preview) already
     shows the effect. At latency 4 (6 stages, no bypass) `acc_checked` needs **0** NOPs in
     program order, because its first level is 22 instructions wide. The bare `acc` needs **4**
     NOPs in program order, or **1** if the compiler reorders. Small designs and small
     partitions are where hazards bite.
   - EDGE: drain the pipeline, then flip `bank` at the right moment.
   - Check: v1 must match v0 instruction for instruction on random programs.
2. **Synthesize v0** for the Arty A7 (Yosys `synth_xilinx` or Vivado) to get the baseline
   resource and timing numbers that v1 is measured against.
3. **Cut host I/O.** Double-buffer the input rows so the host writes cycle *c+1*'s inputs while
   cycle *c* runs, and read outputs as they are written. The target is about 38 clocks per
   simulated cycle instead of 61.
4. **Drop copies the compiler doesn't need.** `old_sum[k]` is `sum[k]` from last cycle. That
   value already sits in the other row of `sum[k]`'s pair until `next sum[k]` is written. Reading
   that row removes 4 of the 11 copies, provided every reader runs before the write. The compiler
   can guarantee that by placing each such write after its readers. Only `next sum[0]`
   (instruction 0) has to move.
5. **More designs, then PicoRV32.** A counter, an FSM and a small ALU exercise the compiler on
   different logic shapes. Then compile and partition PicoRV32 as in the plan.
6. **Tile-level verification from the plan.** Directed tests per instruction, hazard distance
   tests, and millions of random programs against `TileModel`. That model already exists in
   `compiler/lanesim/model.py`.
7. **FORCE** (`0xE2E2` LUT) for fault injection per lane, which needs only compiler support.

## 9. Reproduce every number

```bash
make compile && make smoke && make regress     # the design, the smoke test, 5 UVM tests
make bug-demo && make fault-demo               # the planted bug and the planted fault
make docs                                      # regenerate generated/acc_checked.md

# the bare accumulator, for the comparison tables
python3 compiler/lsc.py --top acc --out build/acc_plain bench/designs/acc/acc.v
python3 docs/scripts/docgen.py --build build/acc_plain --out build/acc_plain/figures
```

Clocks per simulated cycle come from the last line of `build/acc/logs/acc_random_test.log`
(`$finish at 306ns`, with a 10 ps clock in `uvm/design/tb_top.sv`).

## 10. References

1. *Multi-Test Simulation Processor: Architecture and Demo Plan*, "Tile spec" tab: pipeline,
   bypass, sizing, verification plan. [claude.ai/artifact/5j2zT2p8M7s2T12JR7ZcvU](https://claude.ai/artifact/5j2zT2p8M7s2T12JR7ZcvU)
2. *How a Simulation Tile Works, From Scratch*: the tutorial behind this design, with the
   accumulator walkthrough and hazards. [claude.ai/artifact/DbX3xaqjXBQr75YdewYrj8](https://claude.ai/artifact/DbX3xaqjXBQr75YdewYrj8)
3. Yosys command reference: `abc`, `dffunmap` and the other technology-mapping passes.
   [yosyshq.readthedocs.io](https://yosyshq.readthedocs.io/projects/yosys/en/latest/cmd/index_passes_techmap.html)
4. *ABC: A System for Sequential Synthesis and Verification*, Berkeley Logic Synthesis and
   Verification Group. [people.eecs.berkeley.edu/~alanmi/abc](https://people.eecs.berkeley.edu/~alanmi/abc/)
5. Z. Barzilai, J. L. Carter, B. K. Rosen, J. D. Rutledge, "HSS: A High-Speed Simulator," IBM,
   1987: compiled-code simulation of 16 or 32 patterns per machine word.
   [IBM Research](https://research.ibm.com/publications/hssa-high-speed-simulator)
6. M. L. Bushnell, V. D. Agrawal, *Essentials of Electronic Testing for Digital, Memory and
   Mixed-Signal VLSI Circuits*, Springer, 2000, ch. 5 (fault simulation, including parallel
   pattern simulation).
7. M. M. Denneau, "The Yorktown Simulation Engine," DAC 1982: a processor-based logic
   simulation machine. [IBM Research](https://research.ibm.com/publications/the-yorktown-simulation-engine)
8. Related modern work:
   - M. Emami et al., "Manticore: Hardware-Accelerated RTL Simulation with Static Bulk-Synchronous
     Parallelism," ASPLOS 2023: statically scheduled simulation cores on an FPGA.
     [arXiv:2301.09413](https://arxiv.org/abs/2301.09413)
   - H. Wang, S. Beamer, "RepCut: Superlinear Parallel RTL Simulation with Replication-Aided
     Partitioning," ASPLOS 2023. [eScholarship](https://escholarship.org/content/qt1345b80b/qt1345b80b.pdf)
   - D.-L. Lin et al., "From RTL to CUDA: A GPU Acceleration Flow for RTL Simulation with Batch
     Stimulus," ICPP 2022: many stimuli at once, the same goal as lanes.
     [NVIDIA Research](https://research.nvidia.com/publication/2022-08_rtl-cuda-gpu-acceleration-flow-rtl-simulation-batch-stimulus)
   - Z. Guo, Y. Zhang, H. Ren, "GEM: GPU-Accelerated Emulator-Inspired RTL Simulation," DAC 2025.
     [NVIDIA Research](https://research.nvidia.com/publication/2025-06_gem-gpu-accelerated-emulator-inspired-rtl-simulation)
9. AMD, *7 Series FPGAs CLB User Guide* (UG474), "Distributed RAM": synchronous write,
   asynchronous read. [docs.amd.com](https://docs.amd.com/r/en-US/ug474_7Series_CLB/Distributed-RAM-SLICEM-Only)
10. AMD, *7 Series FPGAs Memory Resources User Guide* (UG473): block RAM, synchronous read
    with an optional output register. [docs.amd.com](https://docs.amd.com/v/u/en-US/ug473_7Series_Memory_Resources)
11. Verilator user guide (`--binary`, `--timing`, `--assert`) and UVM for Verilator.
    [verilator.org/guide](https://verilator.org/guide/latest/) ·
    [chipsalliance/uvm-verilator](https://github.com/chipsalliance/uvm-verilator)
12. GitHub, "Creating diagrams": how the Mermaid blocks in this review are drawn.
    [docs.github.com](https://docs.github.com/en/get-started/writing-on-github/working-with-advanced-formatting/creating-diagrams)

[1]: #10-references
[2]: #10-references
[3]: #10-references
[4]: #10-references
[5]: #10-references
[6]: #10-references
[7]: #10-references
[8]: #10-references
[9]: #10-references
[10]: #10-references
[11]: #10-references
[12]: #10-references

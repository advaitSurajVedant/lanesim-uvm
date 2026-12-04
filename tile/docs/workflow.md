# The LaneSim workflow, start to finish

This walks one design, the 4-bit accumulator in `bench/designs/acc/`, through every step: from Verilog
to a program, onto the tile, and through the tests. Every number below comes from a real run.

```mermaid
flowchart LR
  rtl["bench/designs/acc/*.v<br/>your RTL"] --> yosys["Yosys<br/>LUTs + flip-flops"]
  yosys --> lsc["lsc compiler<br/>rows, levels, program"]
  lsc --> prog["build/acc/<br/>prog.hex + map"]
  prog --> tile["lanesim_tile_v0<br/>64 lanes"]
  uvm["UVM test<br/>64 lane tests"] --> tile
  uvm --> refs["64 copies of the RTL<br/>in Verilator"]
  tile --> sb["scoreboard<br/>every lane, every cycle"]
  refs --> sb
```

## 0. The idea in one picture

A normal simulator runs one test at a time. LaneSim stores every signal of the design as a
**row of 64 bits, one bit per test**, and computes the design one 4-input LUT at a time. One
LUT instruction updates one signal for all 64 tests in a single clock:

```
            test 63 ...  test 2  test 1  test 0
row sum[0]     1            0       1       1      <- each column is a different test
row in[0]      0            1       1       0
row rst        0            0       0       1
row en         1            1       0       1
                   |  one LUT instruction, table 0708, reads these 4 rows
                   v
row next sum[0] (computed for all 64 tests in the same clock)
```

Lanes never talk to each other, and there are no branches, so 64 tests cost about the same time
as one.

## 1. Write the design

`bench/designs/acc/acc.v` is an ordinary accumulator: `sum <= rst ? 0 : en ? sum + in : sum`, with
`carry` for overflow.

`bench/designs/acc/acc_checked.v` wraps it with three **checks written as plain logic**, because only
synthesizable logic can run on the tile:

| Output | Fires when |
|---|---|
| `fail[0]` | one cycle after `rst`, `sum` is not 0 |
| `fail[1]` | one cycle after a cycle with `en = 0`, `sum` changed |
| `fail[2]` | one cycle after a cycle with `en = 1`, `sum` is not old sum + old in |

Each fail bit ends up as a row, so after every cycle the host knows exactly which of the 64 tests
broke which rule. Any output whose name starts with `fail` is treated as a check by the testbench.

`bench/designs/acc/design.mk` tells the build which module is the top (`acc_checked`) and which files
and tests belong to it.

## 2. Compile: `make compile`

```
$ make compile
lsc: acc_checked: 24 LUTs + 11 copies, 15 flip-flops, 3 levels -> 36 instructions, 58 rows (ff_base 28)
lsc: yosys 0.5 s, compile 4 ms, wrote build/acc/
lsc: check passed: program matches the netlist for 200 random cycles on 64 lanes
```

### 2a. Yosys: Verilog to LUTs (`../compiler/lanesim/netlist.py`)

The compiler runs this Yosys script (saved as `build/acc/synth.ys`):

| Command | Why |
|---|---|
| `synth -flatten` | generic synthesis into one flat module |
| `async2sync` | the tile samples at clock edges, so async resets become sync |
| `dffunmap` | flip-flop enables and sync resets become logic: only plain D flip-flops remain |
| `abc -lut 4` | map all logic into 4-input LUTs: **one LUT becomes one instruction** |

For `acc_checked` that gives 24 LUTs and 15 flip-flops (`build/acc/stat.txt`).

### 2b. lsc: LUTs to a program (`../compiler/lanesim/compile.py`)

**Give every signal a row.**

```
row 0          constant 0 in every lane
row 1          constant 1 in every lane
rows 2-7       inputs: rst, en, in[0..3]          (the host writes these every cycle)
rows 8-27      LUT outputs ("comb rows")
rows 28-57     flip-flops, two rows each: 28/29 = sum[0], 30/31 = sum[1], ...
```

**Flip-flops get two rows** (current value and next value), because every flip-flop must update
at the same instant while the tile computes one LUT at a time. A LUT that reads `sum[0]` reads
the current row (`nb = 0`); the LUT that computes the next `sum[0]` writes the other row
(`nb = 1`); EDGE flips which row counts as current. Details in [isa.md](isa.md).

**Copies.** A flip-flop whose next value is not computed by its own LUT (here: `old_in` takes an
input, `old_sum` takes another flip-flop, `valid` takes a constant 1) gets a one-input copy LUT.
That is where the 11 copies come from.

**Order the LUTs by level** so every LUT runs after the LUTs it reads: level 1 reads only inputs
and flip-flops, level 2 reads level 1, and so on. The accumulator has 3 levels.

**Emit** one LUT instruction per node, then EDGE. Part of `build/acc/prog.lst`:

```
   #  level  op   table  sources (row:signal)                     -> dst  computes
   0  L1   LUT  0708  4:in[0], 3:en, 2:rst, 28:sum[0]              -> 28n  next sum[0]
  12  L1   LUT  aaaa  2:rst                                        -> 38n  next was_rst (copy)
  27  L2   LUT  0040  22:t22, 36:valid, 38:was_rst                 -> 21  fail[0]
  29  L2   LUT  0c0a  30:sum[1], 26:t26, 2:rst, 3:en               -> 30n  next sum[1]
  34  L3   LUT  00b2  34:sum[3], 24:t24, 7:in[3]                   -> 27  carry
  35       EDGE        end of the simulated cycle: flip bank
```

`28n` means row 28 with `nb = 1`: the next value of `sum[0]`. `t22` is a wire Yosys made up,
named by its row.

### 2c. What lands in `build/acc/`

| File | Used by | What it is |
|---|---|---|
| `prog.hex` | tile, testbench | 36 instructions, one per line, 20 hex digits each |
| `prog.lst` | you | the listing above |
| `map.json` | tools | rows of every input and output bit, `ff_base`, rows to initialise |
| `program.json` | tools | every instruction and every used row as data; `make docs` draws its figures from it |
| `design_map_pkg.sv` | testbench | the same map as SystemVerilog constants (`IN_FIELD`, `OUT_FIELD`, ...) |
| `ref_lanes.sv` | testbench | 64 copies of `acc_checked`, one per lane, wired to per-lane vectors |
| `netlist.json`, `yosys.log`, `stat.txt` | debugging | Yosys output |

### 2d. The self-check

Before any RTL runs, `lsc` simulates the program with a model of the tile
(`../compiler/lanesim/model.py`, `TileModel`) and the Yosys netlist directly (`NetlistModel`),
with the same random inputs on all 64 lanes for 200 cycles, and compares every output. If the
row allocation, flip-flop pairs, copies, levels or output rows were wrong, this fails first.

## 3. Run it on the tile

`uvm/ref/lanesim_tile_v0.sv` is the simplest correct tile: one instruction per clock, no pipeline,
1,024 rows of 64 bits, 1,024 instruction slots. The host (here, the testbench) uses it like
this:

```
once:             load prog.hex          write constants and flip-flop start values
every cycle:      write 6 input rows  -> pulse start -> 36 clocks running -> done -> read 8 output rows
                  (rst, en, in[0..3])                   (one per instruction)   (sum, carry, fail)
```

The tile spends 36 clocks per simulated cycle on the accumulator, whether one lane is in use or
all 64. `make smoke` runs exactly this loop from a plain SystemVerilog testbench
(`bench/acc_smoke_tb.sv`): lane i adds i % 16 every cycle, and lanes 48-63 also hold on every third
cycle. It checks all 64 lanes against a simple model every cycle:

```
$ make smoke
cycle | lane 0 (in=0) | lane 1 (in=1) | lane 5 (in=5) | lane 50 (in=2, holds)
    0 | sum  0        | sum  0        | sum  0        | sum  0
    1 | sum  0        | sum  0        | sum  0        | sum  0
    2 | sum  0        | sum  1        | sum  5        | sum  2
    3 | sum  0        | sum  2        | sum 10        | sum  2
    4 | sum  0        | sum  3        | sum 15        | sum  4
    5 | sum  0        | sum  4        | sum  4        | sum  6
...
20 simulated cycles x 64 lanes, 36 instructions per cycle: SMOKE TEST PASSED
```

Outputs show the value **at the clock edge**, before the flip-flops update, the same thing a
testbench samples at the edge. That is why cycle 2 shows 1 for lane 1: cycle 0 resets, cycle 1
is the first add, and its result is visible from cycle 2.

## 4. Test it: `make regress`

The UVM testbench in `uvm/design/` runs **64 tests per simulation**, one per lane, and checks every lane
against the original RTL. [testbench.md](testbench.md) has the class-by-class tour.

```mermaid
flowchart LR
  test["acc_mixed_test<br/>64 lane tests"] --> seq["batch_seq"]
  seq --> drv["lanes_driver"]
  drv -- "host port" --> tile["lanesim_tile_v0"]
  drv -- "same inputs" --> refs["ref_lanes<br/>64 x acc_checked"]
  tile --> tmon["tile_monitor"]
  refs --> rmon["ref_monitor"]
  tmon --> sb["lanes_scoreboard"]
  rmon --> sb
  rmon --> cov["acc_coverage"]
```

What gets checked, every cycle, in every lane:

| Layer | Where | Catches |
|---|---|---|
| Tile vs RTL | scoreboard: every output bit on the tile must equal the same RTL in Verilator | tile and compiler bugs |
| Design checks on the tile | scoreboard: every `fail*` output must be 0 | design bugs, at tile speed |
| SVA on the design | `uvm/sva/acc_sva.sv`, bound into all 64 reference copies | design bugs, in the simulator |
| SVA on the tile | `uvm/sva/tile_sva.sv`, bound into the tile | broken host protocol or compiler rules |

```
$ make regress
test               cycles lanes ok mismatch checks   SVA   time  result
acc_smoke_test         40    64/64        0      0     0   0.1s  PASS
acc_random_test       500    64/64        0      0     0   0.8s  PASS
acc_mixed_test        300    64/64        0      0     0   0.4s  PASS
acc_corner_test       200    64/64        0      0     0   0.3s  PASS
acc_reset_test        300    64/64        0      0     0   0.5s  PASS
```

`acc_mixed_test` is the batch: lanes 0-7 random, 8-15 overflow, 16-23 hold, 24-31 reset,
32-39 count, 40-47 walk, 48-55 max, 56-63 idle, all in one run.

### Do the checks have teeth?

Two demos plant a problem on purpose:

```
$ make bug-demo        # bench/designs/acc_bug: reset only works when en = 1
test               cycles lanes ok mismatch checks   SVA   time  result
acc_mixed_test        300    38/64        0    307   307   0.4s  BUG CAUGHT
    failing lanes, as lane(lane test@first bad cycle): 0(random@28) 1(random@63) ... 31(reset@25)

$ make fault-demo      # one truth-table bit flipped in prog.hex
test               cycles lanes ok mismatch checks   SVA   time  result
acc_mixed_test        300    24/64     2151      0     0   0.4s  FAULT CAUGHT
```

In the bug demo the tile still matches the RTL exactly (0 mismatches): it faithfully simulates the
buggy design, and the design's checks catch the bug. The compiled checks and the SVA agree
(307 each), and only lanes whose tests reset while `en = 0` with a nonzero sum fail; the
`count`, `walk`, `max` and `idle` lane tests never do that, so their lanes pass. In the fault demo the design is fine but the program
is wrong, and the scoreboard catches the tile disagreeing with the RTL.

## 5. When something fails

1. The regress line shows which lanes failed, which lane test each one ran, and the first cycle
   that went wrong, e.g. `17(hold@4)`.
2. The full log is `build/<design>/logs/<test>.log`. Each error names the cycle, the lane, the
   signal and both values:
   `cycle 2 lane 3 (random): carry is 0 on the tile but 1 in the reference RTL`
3. Re-run just that test, with the same or another seed: `make sim TEST=acc_random_test SEED=7`.
4. `build/<design>/prog.lst` maps every row to its signal, so a wrong output row leads back to
   the LUTs that compute it.

## 6. Add your own design

1. Put the Verilog in `bench/designs/<name>/`. One clock, rising edge; name any check outputs `fail*`.
2. Write `bench/designs/<name>/design.mk` (copy `bench/designs/acc/design.mk`).
3. `make compile DESIGN=<name>`: if the self-check passes, the program is right.
4. Write a tests package like `uvm/design/acc_tests_pkg.sv`: one `lane_stim` class per kind of lane test
   and one UVM test per mix, then `make regress DESIGN=<name>`.

## 7. Review a version

Each version of the tile gets a design review in [docs/reviews/](reviews/README.md): every element,
why it is built that way, what it costs, and what comes next. `make docs` draws the compiled
design's figures (data flow, row map, pipeline preview, full program) into the newest review.

## Words used here

| Word | Meaning |
|---|---|
| lane | one test; bit *i* of every row belongs to lane *i* |
| row | 64 bits of state memory holding one signal bit for all lanes |
| row field | `{nb, addr}`, how instructions and the host name a row |
| nb, bank | next-bank bit and the register EDGE flips; together they pick a flip-flop's current or next row |
| level | how many LUTs deep a LUT is; a LUT runs after every LUT it reads |
| copy | a one-input LUT (`tt = aaaa`) that moves a value into a flip-flop's next row |
| simulated cycle | one clock cycle of the design; costs one run of the program (36 tile clocks here) |

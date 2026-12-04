# LaneSim

**A custom processor that simulates a hardware design, 64 tests at a time.**

A normal simulator runs one test, then the next. LaneSim turns the design into a short
program and runs that program on a processor where every instruction works on 64 tests at once.

## 1. A design becomes a program

Any digital design can be rebuilt from two things: 4-input lookup tables (LUTs) and flip-flops.
The compiler does that rebuild, then writes one instruction per LUT.

```mermaid
flowchart LR
  V["Verilog design<br/><code>sum <= sum + in</code>"] --> Y["Yosys<br/>breaks it into<br/>4-input LUTs"]
  Y --> N["LUT netlist<br/>24 LUTs, 15 flip-flops"]
  N --> P["Program<br/>36 instructions"]
```

One instruction is one LUT:

```mermaid
flowchart LR
  s0["source row 0"] --> L
  s1["source row 1"] --> L
  s2["source row 2"] --> L
  s3["source row 3"] --> L
  L["16-bit truth table<br/>picks an output for<br/>each input combination"] --> d["destination row"]
```

The numbers are for the example design, a 4-bit accumulator with checks.

## 2. One instruction runs 64 tests

Every signal of the design is one 64-bit row of memory. Bit 0 belongs to test 0, bit 1 to test 1,
and so on. An instruction reads whole rows and writes a whole row.

```
              test 63 ......... test 2  test 1  test 0
row 2  rst       0                0       1       0
row 3  en        1                1       0       1
row 4  in[0]     1                0       1       1
```

So the cost of one simulated clock cycle is the number of instructions, whether 1 test is running or 64.

## 3. The tile

The processor is called a tile. It has two memories and one job: fetch an instruction, look up
four rows, apply the truth table, write one row.

```mermaid
flowchart LR
  subgraph tile["tile"]
    direction LR
    PM["program memory<br/>1,024 instructions"] --> F["fetch +<br/>decode"]
    F --> R["read 4 rows"]
    SM[("state memory<br/>1,024 rows x 64 bits")] --> R
    R --> X["apply the<br/>truth table<br/>to 64 lanes"]
    X --> W["write 1 row"]
    W --> SM
  end
  H["host"] -- "write inputs · start" --> tile
  tile -- "done · read outputs" --> H
```

A flip-flop gets two rows, current and next. The last instruction of the program swaps them all
at once, which is the design's clock edge.

There are three versions of the tile. Each must give the same answers as v0.

| Version | Pipeline | Why it exists |
|---|---|---|
| v0 | 1 stage | Simple enough to trust by reading |
| v1 | 6 stages, bypass | Fits FPGA block RAM |
| v2 | 10 stages, 4 memory banks | Half the logic depth of v1, a quarter of the state memory |

## 4. The host link (in progress)

Today the host shares the tile's clock and the tile waits while the host writes inputs and reads
outputs: 24 of 66 clocks per simulated cycle on v1. The host link puts FIFOs between them so the
host can run on its own clock and queue work ahead.

```mermaid
flowchart LR
  H["host<br/>its own clock"] -- "commands" --> CF["FIFO"] --> T["tile"]
  T --> RF["FIFO"] -- "results" --> H
```

## Parts

| Part | What it does | State |
|---|---|---|
| [tile](tile/) | Runs the program, 64 tests per instruction | v0, v1, v2 pass all UVM tests. Synthesized, not yet placed and routed |
| [compiler](compiler/) | Turns Verilog into a tile program | Working. Checks every program against the netlist |
| [hostlink](hostlink/) | Lets a host on another clock queue work for the tile | Spec written. RTL not started |

Each part's README is its spec. Each part's `TESTPLAN.md` lists what is tested and how.

## Try it

```bash
cd tile
scripts/setup_tools.sh   # Yosys, Verilator, UVM into ~/tools (about 600 MB, no sudo)
make isa-regress         # UVM: random programs on v1 beside v0
make regress             # UVM: a real design on the tile against its own RTL
make help
```

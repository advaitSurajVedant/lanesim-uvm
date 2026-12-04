# LaneSim

**Hardware that simulates a digital design, 64 tests at a time.**

A normal simulator runs one test of a design, then the next. LaneSim compiles the design into a
program and runs it on a processor built for that program, where every instruction works on 64
tests at once.

![The LaneSim system](docs/img/system.svg)

## How it works

1. **The design becomes a program.** Any digital design can be rebuilt from 4-input lookup
   tables (LUTs) and flip-flops. The compiler does that and writes one instruction per LUT.
2. **Every signal is a row of 64 bits.** Bit 0 belongs to test 0, bit 1 to test 1, and so on.
   One test is called a lane.

   ```
                lane 63 ........ lane 2  lane 1  lane 0
   row  rst        0               0       1       0
   row  en         1               1       0       1
   row  in[0]      1               0       1       1
   ```

3. **A tile runs the program.** One instruction reads four rows and writes one, so it computes
   one LUT for all 64 lanes in one clock. One run of the program is one clock cycle of the design.
4. **The host feeds it.** For every clock cycle of the design the host writes the input rows,
   starts the run and reads the output rows.

So a simulated clock cycle costs one clock per instruction, whether 1 test is running or 64.

## Parts

| Part | What it does | State |
|---|---|---|
| [compiler](compiler/README.md) | Turns a Verilog design into a program | Works for one tile |
| [tile](tile/README.md) | Runs a program on 64 lanes | RTL and UVM testbench. Synthesized, not placed and routed |
| [cluster](cluster/README.md) | Several tiles running one design, and the connections between them | One tile today. Not designed yet |
| [hostlink](hostlink/README.md) | Lets a host on its own clock queue work for the cluster | Specification. No RTL yet |

Each part's page says exactly what goes into it and what comes out.

## Numbers so far

The example design is a 4-bit accumulator with three checks compiled in.

| | Value | Measured by |
|---|---|---|
| The design | 24 LUTs, 15 flip-flops | Compiler |
| Its program | 38 instructions | Compiler |
| One simulated cycle, 64 tests | 48 clocks to run, 24 for the host to write inputs and read outputs | UVM driver |
| One tile | 2,086 LUTs, 1,554 flip-flops, 9 block RAMs on an AMD 7-series FPGA | Yosys |
| Longest path in the tile | 6 gates between registers | Yosys netlist |

Not known yet: the clock frequency. The tile is synthesized but not placed and routed, so there
is no speed comparison with a software simulator.

## Try it

```bash
tools/setup_tools.sh     # Yosys, Verilator and UVM into ~/tools (about 600 MB, no sudo)
cd tile
make compile             # the example design becomes a program
make isa-regress         # UVM: random and directed programs on the tile
make regress             # UVM: the example design on the tile against its own RTL, 64 lanes
make help                # every target
```

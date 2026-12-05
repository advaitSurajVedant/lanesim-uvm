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

So a simulated clock cycle costs one clock per instruction, whether 1 test is running or 64. On a
[cluster](cluster/README.md) it costs one clock per instruction of the longest tile program, plus
one per row copied between tiles.

## Parts

| Part | What it does | State |
|---|---|---|
| [compiler](compiler/README.md) | Turns a Verilog design into a program, or into one program per tile of a cluster | Works for one tile and for a cluster |
| [tile](tile/README.md) | Runs a program on 64 lanes | RTL and UVM testbench. Synthesized, placed and routed (estimate) |
| [cluster](cluster/README.md) | Several tiles running one design, and the exchange that copies rows between them | RTL and UVM testbench. Synthesized without the tiles, placed and routed with 2 tiles (estimate) |
| [hostlink](hostlink/README.md) | Lets a host on its own clock queue work for the cluster | RTL and UVM testbench, against a cluster model. Also tested with the real cluster at the top level. Synthesized, placed and routed (estimate) |
| [cpu](cpu/README.md) | A small RISC-V computer (the PicoRV32 core, not this repository's work, with a RAM and status pins) that will run the controller's program | RTL and UVM testbench, against a model of the memory map. Synthesized, placed and routed (estimate) |

Each part's page says exactly what goes into it and what comes out.

## Top level

Each part's `uvm/` tests only that part; the parts are tested together in `uvm/`.

| Folder | What it holds | State |
|---|---|---|
| [`rtl/`](rtl/README.md) | The parts wired together: `system` | RTL. Placed and routed with 2 tiles (estimate) |
| [`uvm/`](uvm/README.md) | Tests of the parts together | UVM testbench: a controller runs the design through the hostlink on the cluster, compared with the design's RTL. 9 tests, 3 planted wiring bugs caught |

**Planned.** The cluster's own tests still run with real tiles inside the cluster. Moving those
to the top level and giving the cluster a test with no tiles is planned.

## Numbers so far

| | Value | Measured by |
|---|---|---|
| One tile | 1,378 LUTs, 1,715 flip-flops, 9 block RAMs on an AMD 7-series FPGA | Yosys |
| Longest path in the tile | 6 gates between registers | Yosys netlist |
| Clock speed of the tile | 164 to 165 MHz on a Lattice ECP5-85, placed and routed, an estimate | nextpnr |
| Clock speed of a cluster of 2 tiles | 157 to 160 MHz, same method | nextpnr |
| Clocks per simulated cycle of the test design, host through the hostlink | 65: 48 running, 17 for host I/O. With the host on the tile's ports: 74, of them 26 for host I/O. The hostlink against a model of the cluster | UVM simulation |
| Clocks per simulated cycle of the test design split over 2 tiles, host through the hostlink on the real cluster | 75: 53 running, 22 for host I/O. With the host on the cluster's ports: 92, of them 39 for host I/O. Inside one `RUN` of 100: 54 | UVM simulation (`make perf` in the main directory) |
| Clock speed of the system, 2 tiles | `cluster_clk` 149 to 151 MHz, `host_clk` 210 to 218 MHz, same method | nextpnr (`make fmax` in the main directory) |

Not known yet: how fast it runs on a board. The clock speeds are place-and-route estimates, so
there is no speed comparison with a software simulator.

## Try it

```bash
tools/setup_tools.sh     # Yosys, Verilator and UVM into ~/tools (about 600 MB, no sudo)
cd tile
make compile             # a test design becomes a program
make isa-regress         # UVM: random and directed programs on the tile
make regress             # UVM: the test design on the tile against its own RTL, 64 lanes
make help                # every target
```

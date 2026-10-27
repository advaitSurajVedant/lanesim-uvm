# LaneSim

**Run 64 tests of an RTL design at once, on a small processor built for simulating hardware.**

LaneSim compiles a Verilog design into a program of 4-input LUT instructions and runs it on a
*tile*: a processor whose state memory rows are 64 bits wide, one bit per test. One instruction
evaluates one LUT of the design for all 64 tests in a single clock.

Status: the first tile is in `rtl/lanesim_tile_v0.sv` (single-cycle, 64 lanes, 1,024 rows,
instructions LUT, EDGE and NOP). The compiler, a first test design and the testbench come next.

Tools: `scripts/setup_tools.sh` installs Yosys, Verilator and UVM into `~/tools` without sudo.

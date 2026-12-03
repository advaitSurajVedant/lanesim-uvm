# LaneSim

**Run 64 tests of an RTL design at once, on a small processor built for simulating hardware.**

LaneSim compiles a Verilog design into a program of 4-input LUT instructions and runs it on a
*tile*: a processor whose state memory rows are 64 bits wide, one bit per test. One instruction
evaluates one LUT of the design for all 64 tests in a single clock, so a batch of 64 tests costs
about as much as one.

This repository holds the first working version:

- **`tb/ref/lanesim_tile_v0.sv`**, the simplest correct tile: single-cycle, 64 lanes, 1,024 rows,
  three instructions (LUT, EDGE, NOP);
- **`compiler/`**, which turns Verilog into a tile program using Yosys, and checks the result
  against the netlist before anything runs;
- **`designs/acc/`**, a 4-bit accumulator with built-in checks, the first design it runs;
- **`tb/`**, a UVM testbench that runs 64 different tests per simulation and checks every lane,
  every cycle, against the same RTL in Verilator, plus SystemVerilog assertions.

## Quick start

On Linux (tested on Debian 12):

```bash
sudo apt install build-essential python3 git curl   # if missing: C++ compiler, make, python
scripts/setup_tools.sh   # Yosys, Verilator and UVM into ~/tools, no sudo (about 600 MB)

make compile             # Verilog -> tile program, then a self-check against the netlist
make smoke               # 20 cycles x 64 lanes on the tile, plain SystemVerilog, no UVM
make regress             # 5 UVM tests x 64 lane tests each
make bug-demo            # a planted design bug, caught in exactly the lanes that hit it
make fault-demo          # one flipped bit in the program, caught by the scoreboard
```

`make help` lists every target. The UVM build takes a few minutes the first time.

```
$ make regress
test               cycles lanes ok mismatch checks   SVA   time  result
acc_smoke_test         40    64/64        0      0     0   0.1s  PASS
acc_random_test       500    64/64        0      0     0   0.8s  PASS
acc_mixed_test        300    64/64        0      0     0   0.4s  PASS
acc_corner_test       200    64/64        0      0     0   0.3s  PASS
acc_reset_test        300    64/64        0      0     0   0.5s  PASS
```

## How it works

```mermaid
flowchart LR
  rtl["designs/acc/*.v<br/>your RTL"] --> yosys["Yosys<br/>LUTs + flip-flops"]
  yosys --> lsc["lsc compiler<br/>rows, levels, program"]
  lsc --> prog["build/acc/<br/>prog.hex + map"]
  prog --> tile["lanesim_tile_v0<br/>64 lanes"]
  uvm["UVM test<br/>64 lane tests"] --> tile
  uvm --> refs["64 copies of the RTL<br/>in Verilator"]
  tile --> sb["scoreboard<br/>every lane, every cycle"]
  refs --> sb
```

1. **Synthesize.** Yosys maps the design to 4-input LUTs and plain D flip-flops. The accumulator
   with its checks is 24 LUTs and 15 flip-flops.
2. **Compile.** `compiler/lsc.py` gives every signal a row (flip-flops get two: current and
   next), sorts the LUTs into levels, and emits one LUT instruction per LUT and an EDGE at the
   end: 36 instructions.
3. **Run.** Each simulated clock cycle, the host writes the input rows, pulses `start`, and the
   tile runs the 36 instructions, one per clock, for all 64 lanes at once. EDGE flips which row of
   each flip-flop pair is current, so the clock edge costs no copying. Then the host reads the
   output rows.
4. **Check.** The UVM testbench gives each lane its own test, drives the same inputs into 64
   copies of the RTL in Verilator, and compares the tile's outputs with theirs bit by bit. The
   design's checks (outputs named `fail*`) and SVA assertions catch bugs in the design itself.

The full walkthrough, with the program listing and every intermediate file, is in
[docs/workflow.md](docs/workflow.md).

## Repository map

| Path | Contents |
|---|---|
| `rtl/` | `lanesim_pkg.sv` (instruction format, bank rule) and `lanesim_tile_v0.sv` |
| `compiler/` | `lsc.py` command and the `lanesim` package: Yosys flow, compiler, emitters, models |
| `designs/` | designs to run on the tile; each has a `design.mk` (`acc`, and `acc_bug` with a planted bug) |
| `tb/` | smoke test, UVM environment, accumulator tests, assertions |
| `scripts/` | tool setup, regression runner, fault injection, figure generator for the reviews |
| `docs/` | [workflow](docs/workflow.md), [instruction set and host port](docs/isa.md), [testbench](docs/testbench.md) |
| `docs/reviews/` | [design reviews](docs/reviews/README.md), one per version: [001, the v0 tile](docs/reviews/001-v0-single-cycle-tile/README.md) |
| `build/` | everything generated (not in git) |

## What v0 is and isn't

v0 is built to be easy to read and obviously correct, not fast. It runs one instruction per
clock with no pipeline, and its memories have asynchronous reads, which suits simulation but on
an FPGA would become LUT RAM rather than block RAM. The full design review, with every element,
the reasoning behind it and measured costs, is
[docs/reviews/001](docs/reviews/001-v0-single-cycle-tile/README.md). Next steps:

- **v1 tile**: the same instructions on a 6-stage pipeline around block RAM, with a bypass for
  results that are not written back yet;
- **more instructions**: TRACE (waveforms), SEND and RECV (designs split across tiles);
- **bigger designs**: PicoRV32 as the next design, then an FPGA build.

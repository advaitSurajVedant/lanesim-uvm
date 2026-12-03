# LaneSim v2 and v3: pipelined tiles, verified with UVM

**A processor that runs 64 tests of an RTL design at once, rebuilt as a 6-stage pipeline around
FPGA block RAM, and checked instruction by instruction against the original single-cycle version.**

LaneSim compiles a Verilog design into a program of 4-input LUT instructions and runs it on a
*tile*, whose state memory rows are 64 bits wide: one bit per test. One instruction evaluates one
LUT of the design for all 64 tests at once. This repository starts from
[LaneSim v0](https://github.com/advaitSurajVedant/lanesim) (a simple single-cycle tile) and adds:

- **`rtl/lanesim_tile_v2.sv`**: the same instruction set as a 6-stage pipeline (PC, IF, DEC, RD,
  EX, WB) around synchronous block RAM, one instruction per clock, with a bypass for results 1-3
  slots old, EDGE drain, and a replicated truth-table register;
- **an instruction-level UVM environment** that runs v0 and v2 side by side, checks both against
  an instruction-set model, and measures coverage of every hazard the pipeline must handle;
- **assertions** on the pipeline's timing and protocol, and **mutants** (each bypass path switched
  off in turn) to show the tests can tell;
- the original **64-lane design tests**, now running on v2;
- **`rtl/lanesim_tile_v3.sv`**: a 10-stage version with the state memory in **4 banks instead of 4
  copies** (a quarter of the bits), forwarding in RD2, OP and EX, and no path longer than 6 gates
  between registers (v2: 13). The compiler places rows so that source *k* of every LUT is in bank
  *k* (`lsc --banks 4`). All the checks above run on v3 too. Why banking and not 4 staggered reads
  from one RAM: [review 003](docs/reviews/003-v3-banked-pipeline/README.md).

### v3: 10 stages, 4 state banks

![v3 pipeline](docs/img/v3_pipeline.svg)

![v3 timing](docs/img/v3_timing.svg)

### v2: 6 stages, 4 state copies

![v2 pipeline](docs/img/v2_pipeline.svg)

## Results

| Check | Result |
|---|---|
| Lockstep, v2 vs v0, random programs | ~4.9 million row reads, 0 mismatches (5 seeds x 400 programs) |
| Instruction-level UVM | 9 of 9 tests pass; coverage closes at 100% |
| Bypass mutants (each path off, all off) | 4 of 4 caught |
| Design tests on v2 (accumulator, 64 lanes) | 5 of 5 pass, 0 mismatches against the RTL |
| Clocks per simulated cycle (accumulator) | v2: 42 running + 24 host I/O; v0: 37 + 24 |
| Resources, Yosys `synth_xilinx` | v2: 1,536 LUT, 753 FF, 8 RAMB36 + 5 RAMB18; v0: 3,400 LUT + 2,160 RAM64M |
| **v3:** lockstep vs v0 | ~5.9 million row reads, 0 mismatches |
| **v3:** UVM (instruction level, design level), mutants | 9 of 9 (closure 100%), 5 of 5, 6 of 6 forwarding mutants caught |
| **v3:** state memory, resources | 64 Kbit (v2: 256 Kbit); 2,047 LUT, 1,554 FF, 4 RAMB36 + 5 RAMB18 |
| **v3:** longest path between registers (`make depth`, unit delay) | 6 gates (v2: 13, plus SRAM access + 14) |
| **v3:** clocks per simulated cycle (accumulator) | 48 running + 24 host I/O (v2: 42 + 24) |

The full design review, including why the pipeline has 6 stages and not 100, is
[docs/reviews/002](docs/reviews/002-v2-pipeline/README.md). How v2 is verified is in
[docs/verification.md](docs/verification.md).

## v3: how much faster (an estimate from the longest path)

Without place-and-route there is no measured clock, but the gate counts give an estimate. Model a
clock period as (gates on the longest path + 3) gate delays, the 3 being the flip-flop's
clock-to-out and setup, plus the SRAM access time S (in gate delays) on any path that starts at an
unregistered SRAM output:

| | v2 | v3 | v3 clock / v2 clock |
|---|---|---|---:|
| Logic only | 13 + 3 = 16 | 6 + 3 = 9 | **1.8x** |
| With v2's program SRAM in its path (S = 10) | S + 14 + 3 = 27 | max(S + 3, 9) = 13 | 2.1x |
| S = 20 (a slow SRAM) | 37 | 23 | 1.6x |

So about **1.8x**, in a range of 1.6x to 2.1x depending on the SRAM. (v3's SRAM stages hold
nothing but the access; v3's banks are 256 rows, which are faster than v2's 1,024, so this is if
anything low.)

**What that is per simulated cycle.** The extra stages cost 4 clocks of drain once per run, that
is once per simulated clock cycle of the design (every EDGE), not once per test. They go to zero
relative to the program length N: what stays is the bank copies (2 on the accumulator, 5.7% on
random netlists).

| Program | v2 clocks per cycle | v3 clocks per cycle | v3 time / v2 time at 1.8x clock |
|---|---:|---:|---:|
| accumulator, N = 36 (38 on v3) | 42 | 48 | 1.58x faster |
| accumulator with host I/O | 66 | 72 | 1.65x faster |
| N = 400, 5.7% copies | 406 | 433 | 1.69x faster |
| N = 4,000, 5.7% copies | 4,006 | 4,238 | 1.70x faster |

The drain could also be hidden completely by letting the next cycle's fetch start while the
previous EDGE drains (the next cycle's flip-flop reads would need the bank flipped per instruction
instead of at WB); that only pays when the host does not write inputs between cycles.

**Why the tile itself has more LUTs and flip-flops.** The design's program is the same apart from
the bank copies; what grows is the tile's hardware. Deeper stages mean every bit in flight sits in
one more register per stage (the 4 x 64-bit operands in OP and EX are 512 of the 801 extra
flip-flops; the `ff_base` tables 96, the precomputed counter about 60), and forwarding at three
stages instead of one adds two layers of 2:1 muxes on 256 bits (most of the 511 extra LUTs). On
an FPGA that is the price of the shorter paths. On an ASIC it is small next to what banking saves:
192 Kbit of SRAM, where one flip-flop is roughly the area of 5 to 10 SRAM bits, so 800 flip-flops
cost about 4,000 to 8,000 bits' worth.

## Quick start

On Linux (tested on Debian 12):

```bash
sudo apt install build-essential python3 git curl   # if missing
scripts/setup_tools.sh   # Yosys, Verilator, z3 and UVM into ~/tools, no sudo (about 600 MB)

make lockstep            # v2 vs v0 on 200 random programs, no UVM, builds in seconds
make isa-regress         # instruction-level UVM tests (first build takes a few minutes)
make regress             # 64-lane design tests on v2 (TILE=v0 for the reference tile)
make mutant-lockstep     # switch off each bypass path; every one must be caught
make synth               # resource counts for v0, v2 and v3

make lockstep-v3         # the same for v3 (programs keep its bank rule)
make isa-regress-v3      # instruction-level UVM on v3
make regress TILE=v3     # design tests on v3, compiled with lsc --banks 4
make mutant-lockstep-v3  # each of v3's 5 forwarding paths off in turn
make depth               # gates on the longest path into every register, v2 and v3
make fuzz-banks          # 300 random netlists through the bank allocator
```

`make help` lists every target.

```
$ make isa-regress
test               cycles lanes ok mismatch checks   SVA    cov   time  result
isa_smoke_test          3    64/64        0      0     0  54.2%   0.0s  PASS
isa_bypass_test       117    64/64        0      0     0  78.9%   0.3s  PASS
isa_short_test         25    64/64        0      0     0  63.0%   0.1s  PASS
isa_random_test       240    64/64        0      0     0  89.0%   5.7s  PASS
isa_hazard_test       240    64/64        0      0     0  89.0%   5.9s  PASS
isa_ff_test           372    64/64        0      0     0  86.0%   8.4s  PASS
isa_host_test           2    64/64        0      0     0  27.4%   0.1s  PASS
isa_error_test          3    64/64        0      0     0  84.9%   0.1s  PASS
isa_closure_test      630    64/64        0      0     0 100.0%  13.3s  PASS

$ make mutant-lockstep
bypass mask 110: CAUGHT (20 mismatches shown, 184 assertion failures)
bypass mask 101: CAUGHT (20 mismatches shown, 228 assertion failures)
bypass mask 011: CAUGHT (20 mismatches shown, 256 assertion failures)
bypass mask 000: CAUGHT (20 mismatches shown, 668 assertion failures)
```

Coverage per test is below 100% by design (only the error test can run off the end of program
memory, for instance); `isa_closure_test` runs every sequence in one simulation and fails unless
all three covergroups reach 100%. The UVM binaries call `z3` at run time for `randomize()`;
`make` puts OSS CAD Suite's tools on PATH, so run them through `make`.

## How v2 is checked

```mermaid
flowchart TB
  gen["isa_gen_pkg<br/>random + directed programs"] --> lock["v2_lockstep_tb<br/>v0 and v2 on the same wires"]
  gen --> uvm["isa_uvm_pkg<br/>agent per tile, virtual sequence"]
  uvm --> sb["scoreboard: each tile vs the ISA model"]
  uvm --> cov["covergroups: hazard distance x source,<br/>priority, instruction mix, run endings"]
  rtl["lanesim_tile_v2"] --- sva["tile_v2_sva<br/>protocol, run length, bank, hazards"]
  design["designs/acc compiled by lsc"] --> lanes["lanes_uvm_pkg<br/>64 lane tests"]
  lanes --> refs["64 copies of the RTL<br/>in Verilator"]
```

| Level | Compared against | Target |
|---|---|---|
| Lockstep | v0, every row, every run | `make lockstep` |
| Instruction-level UVM | an instruction-set model, per tile | `make isa-regress` |
| Design-level UVM | 64 copies of the design's RTL | `make regress` |
| Assertions | the pipeline's own rules | bound into every v2, in all three |

## The v2 pipeline, clock by clock

![v2 timing](docs/img/v2_timing.svg)

A LUT's result reaches the RAM 4 slots after it issues. Readers 1, 2 or 3 slots later get it from
the bypass (the WB register and the two writes before it), so the compiler never has to insert
NOPs. `lsc --latency 4` does insert them, for a v2 built without the bypass.

## Repository map

| Path | Contents |
|---|---|
| `rtl/` | `lanesim_pkg.sv` (instruction format, bank rule), `lanesim_tile_v0.sv`, `lanesim_tile_v2.sv`, `lanesim_tile_v3.sv`, `lanesim_sdp_ram.sv` |
| `tb/isa_*.sv`, `tb/tb_isa_top.sv` | instruction-level UVM: generator, environment, tests, top |
| `tb/tile_v2_sva.sv`, `tb/tile_v3_sva.sv` | assertions and cover points bound into v2 and v3 |
| `tb/v2_lockstep_tb.sv` | v2 vs v0 without UVM |
| `tb/lanesim_tile_v0_sync.sv` | v0 behind v2's synchronous-read host port |
| `tb/lanes_uvm_pkg.sv`, `tb/acc_*`, `tb/tb_top.sv` | 64-lane design tests (from v0, now on v2) |
| `compiler/` | `lsc`: Verilog to tile program via Yosys; `--latency` pads for a tile without bypass |
| `designs/` | the accumulator (`acc`) and a version with a planted bug (`acc_bug`) |
| `scripts/` | tool setup, regression runner, mutants, synthesis, figure generators |
| `docs/` | [verification](docs/verification.md), [instruction set](docs/isa.md), [design reviews](docs/reviews/README.md) |

## Status and next steps

v2 and v3 work in simulation and have been synthesized, but not placed and routed: there is no
clock frequency yet. v3 needs a clock at least 1.14x v2's to win on the accumulator; the depth
numbers suggest it will get that, but only timing can say. Next, from
[review 003](docs/reviews/003-v3-banked-pipeline/README.md#9-next-steps): timing for both tiles,
then cutting the 24 clocks of host I/O per simulated cycle.

# LaneSim: a processor that runs 64 RTL tests at once, verified with UVM

LaneSim compiles a Verilog design into a program of 4-input LUT instructions and runs it on a
*tile*. The tile's state memory rows are 64 bits wide: one bit per test. One instruction evaluates
one LUT of the design for all 64 tests at once.

This repository holds three versions of the tile, the UVM testbenches that check them, and the
compiler that produces their programs.

```mermaid
flowchart LR
  v["Verilog design"] --> c["compiler/ (Python, Yosys)"]
  c --> p["tile program<br/>(LUT instructions)"]
  p --> t["tile (rtl/)<br/>64 lanes = 64 tests"]
  h["host port:<br/>write inputs, run, read outputs"] <--> t
  u["uvm/ testbenches"] --> h
```

## Versions

Each version runs the same instruction set. A later version must match v0 on every row of every run.

| Version | File | What it is | Stages | State memory | Longest path |
|---|---|---|---:|---|---:|
| **v0** | `rtl/lanesim_tile_v0.sv` | Single-cycle reference. Simple enough to trust by reading. | 1 | LUT RAM | not measured |
| **v1** | `rtl/lanesim_tile_v1.sv` | Pipeline around FPGA block RAM. Bypass for results 1 to 3 slots old. | 6 | 4 copies, 256 Kbit | 13 gates |
| **v2** | `rtl/lanesim_tile_v2.sv` | State memory in 4 banks, not 4 copies. Forwarding in 3 stages. | 10 | 4 banks, 64 Kbit | 6 gates |

Why each version exists is in its design review: [v0](docs/reviews/001-v0-single-cycle-tile/README.md),
[v1](docs/reviews/002-v1-pipeline/README.md), [v2](docs/reviews/003-v2-banked-pipeline/README.md).
The estimated clock gain of v2 over v1 (about 1.8x) is in [docs/speedup.md](docs/speedup.md).

![v2 pipeline](docs/img/v2_pipeline.svg)

![v1 pipeline](docs/img/v1_pipeline.svg)

## Repository map

```
rtl/        the three tiles, the shared package (instruction format), the block RAM
uvm/        the UVM testbenches
  isa/        instruction level: random and directed tile programs, checked against a model
  design/     design level: a compiled design on the tile, 64 lanes checked against its RTL
  sva/        assertions bound into the tiles and the design
compiler/   lsc: Verilog to a tile program, through Yosys (Python)
bench/      checks without UVM (lockstep, smoke), the example designs, regression and synthesis scripts
docs/       instruction set, verification plan, design reviews, figures
```

## Where the UVM is

Both testbenches have the same shape. Each class is in its own file, named after the class.

| Folder | Contents | Instruction level (`uvm/isa/`) | Design level (`uvm/design/`) |
|---|---|---|---|
| `agent/` | item, driver, monitor | `host_item`, `tile_driver`, `tile_monitor`, `tile_agent` | `cycle_item`, `lanes_driver`, `tile_monitor`, `ref_monitor` |
| `env/` | scoreboard, coverage, env | `isa_model`, `isa_scoreboard`, `isa_coverage`, `isa_env` | `lanes_scoreboard`, `acc_coverage`, `lanes_env` |
| `seq/` | stimulus | `isa_*_vseq`: one sequence per test | `acc_*_stim`: one stimulus per lane test |
| `tests/` | one file per test | `isa_*_test` (9 tests) | `acc_*_test` (5 tests) |
| top | package and testbench top | `isa_uvm_pkg.sv`, `isa_tests_pkg.sv`, `tb_isa_top.sv` | `lanes_uvm_pkg.sv`, `acc_tests_pkg.sv`, `tb_top.sv` |

The instruction-level testbench puts v0 and the tile under test side by side, sends both the same
host operations, and checks each against an instruction-set model:

```mermaid
flowchart LR
  seq["virtual sequence<br/>uvm/isa/seq/"] --> a0["tile_agent v0"]
  seq --> a1["tile_agent v1 or v2"]
  a0 --> sb["isa_scoreboard<br/>one isa_model per tile"]
  a1 --> sb
  a1 --> cov["isa_coverage<br/>hazard distance x source,<br/>instruction mix, run endings"]
```

What is checked at each level:

| Level | Compared against | Target |
|---|---|---|
| Lockstep (no UVM) | v0, every row, every run | `make lockstep`, `make lockstep-v2` |
| Instruction-level UVM | an instruction-set model, per tile | `make isa-regress`, `make isa-regress-v2` |
| Design-level UVM | 64 copies of the design's RTL | `make regress TILE=v1` (or `v0`, `v2`) |
| Assertions | the pipeline's own timing and protocol rules | bound into every tile, in all three |
| Mutants | each bypass or forwarding path switched off | `make mutant-lockstep`, `make mutant-lockstep-v2` |

The full plan is in [docs/verification.md](docs/verification.md).

## Quick start

On Linux (tested on Debian 12):

```bash
sudo apt install build-essential python3 git curl   # if missing
bench/setup_tools.sh   # Yosys, Verilator, z3 and UVM into ~/tools, no sudo (about 600 MB)

make lockstep            # v1 vs v0 on 200 random programs, no UVM, builds in seconds
make isa-regress         # instruction-level UVM tests (first build takes a few minutes)
make regress             # 64-lane design tests on v1 (TILE=v0 for the reference tile)
make mutant-lockstep     # switch off each bypass path; every one must be caught
make synth               # resource counts for v0, v1 and v2

make lockstep-v2         # the same for v2 (programs keep its bank rule)
make isa-regress-v2      # instruction-level UVM on v2
make regress TILE=v2     # design tests on v2, compiled with lsc --banks 4
make mutant-lockstep-v2  # each of v2's 5 forwarding paths off in turn
make depth               # gates on the longest path into every register, v1 and v2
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

## Results

| Check | Result |
|---|---|
| Lockstep, v1 vs v0, random programs | ~4.9 million row reads, 0 mismatches (5 seeds x 400 programs) |
| Instruction-level UVM | 9 of 9 tests pass; coverage closes at 100% |
| Bypass mutants (each path off, all off) | 4 of 4 caught |
| Design tests on v1 (accumulator, 64 lanes) | 5 of 5 pass, 0 mismatches against the RTL |
| Clocks per simulated cycle (accumulator) | v1: 42 running + 24 host I/O; v0: 37 + 24 |
| Resources, Yosys `synth_xilinx` | v1: 1,536 LUT, 753 FF, 8 RAMB36 + 5 RAMB18; v0: 3,400 LUT + 2,160 RAM64M |
| **v2:** lockstep vs v0 | ~5.9 million row reads, 0 mismatches |
| **v2:** UVM (instruction level, design level), mutants | 9 of 9 (closure 100%), 5 of 5, 6 of 6 forwarding mutants caught |
| **v2:** state memory, resources | 64 Kbit (v1: 256 Kbit); 2,047 LUT, 1,554 FF, 4 RAMB36 + 5 RAMB18 |
| **v2:** longest path between registers (`make depth`, unit delay) | 6 gates (v1: 13, plus SRAM access + 14) |
| **v2:** clocks per simulated cycle (accumulator) | 48 running + 24 host I/O (v1: 42 + 24) |

The full design review, including why the pipeline has 6 stages and not 100, is
[docs/reviews/002](docs/reviews/002-v1-pipeline/README.md). How v1 is verified is in
[docs/verification.md](docs/verification.md).

## The v1 pipeline, clock by clock

![v1 timing](docs/img/v1_timing.svg)

A LUT's result reaches the RAM 4 slots after it issues. Readers 1, 2 or 3 slots later get it from
the bypass (the WB register and the two writes before it), so the compiler never has to insert
NOPs. `lsc --latency 4` does insert them, for a v1 built without the bypass.

## Status and next steps

v1 and v2 work in simulation and have been synthesized, but not placed and routed: there is no
clock frequency yet. v2 needs a clock at least 1.14x v1's to win on the accumulator; the depth
numbers suggest it will get that, but only timing can say. Next, from
[review 003](docs/reviews/003-v2-banked-pipeline/README.md#9-next-steps): timing for both tiles,
then cutting the 24 clocks of host I/O per simulated cycle.

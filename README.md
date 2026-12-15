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
4. **A small CPU feeds it.** The compiler also writes the design as an **image**, a list of
   32-bit words. The image streams into the CPU, which passes each word on to the tiles and keeps
   none of it, so the CPU's memory does not limit the size of the design. Then, for every step,
   the CPU's firmware writes the input rows, starts the run and reads the output rows.

So a simulated clock cycle costs one clock per instruction, whether 1 test is running or 64. On a
[cluster](src/components/cluster/README.md) it costs one clock per instruction of the longest tile
program, plus one per row copied between tiles, plus 16, plus any stalls ([timing](src/components/cluster/README.md#timing)).

## Two questions

LaneSim answers one question for its users. This repository must answer another one first. Every
page keeps them apart.

| | Question 1 | Question 2 |
|---|---|---|
| The question | Does LaneSim run the design (the input RTL) exactly as the RTL says? | Is the design (the input RTL) itself right? |
| Who asks it | This repository | A user of LaneSim |
| What answers it | The UVM testbenches: the same RTL in Verilator beside LaneSim, compared row by row. A bug planted in LaneSim's RTL must show as a mismatch | The design's own checks (outputs named `fail*`) and the outputs the host reads. LaneSim adds no checks and holds no expected values |
| A bug in LaneSim | A mismatch against Verilator | Not this question's job |
| A bug in the design | No mismatch: LaneSim and Verilator run the same RTL and agree | The design's check fires, in the lanes that hit the bug |

A comparison with Verilator checks LaneSim, not the design. The image holds the design only: no
test vectors, no expected values.

## Components

| Component | What it does | State |
|---|---|---|
| [compiler](src/components/compiler/README.md) | Turns a Verilog design into a program, or into one program per tile of a cluster, and into an image the CPU streams in | Works for one tile and for a cluster, image included |
| [tile](src/components/tile/README.md) | Runs a program on 64 lanes | RTL and UVM testbench. Synthesized, placed and routed (estimate) |
| [cluster](src/components/cluster/README.md) | Starts several tiles together, waits for all, and copies rows between them. The tiles are outside it | RTL and UVM testbench of the cluster alone, with a tile responder. Synthesized, placed and routed alone (estimate) |
| [hostlink](src/components/hostlink/README.md) | Lets a host on its own clock queue work for the cluster; registers for a CPU's bus | RTL and UVM testbench, against a cluster model and, for the registers, a bus agent in place of the CPU. Also tested with the real cluster at the top level. Synthesized, placed and routed (estimate) |
| [cpu](src/components/cpu/README.md) | A small RISC-V computer (the PicoRV32 core, not this repository's work, with a RAM, status pins and an input stream port). At the top level it runs the firmware | RTL and UVM testbench, against a model of the memory map. Synthesized, placed and routed (estimate) |

Each component's page says exactly what goes into it and what comes out.

## Top level

Each component's `uvm/` tests only that component; the components are tested together in `src/uvm/`.
The table of everything in `src/` is [src/README.md](src/README.md).

| Folder | What it holds | State |
|---|---|---|
| [`src/rtl/`](src/rtl/README.md) | The components wired together: `system_cluster` (the cluster and its tiles), `system` (the hostlink and `system_cluster`) and `lanesim` (the CPU, the hostlink's registers and `system`: the whole machine) | `system_cluster`, `system`: RTL, placed and routed with 2 tiles (estimate). `lanesim`: RTL, lint clean, placed and routed with 2 tiles (estimate), simulated with the firmware |
| [`src/fw/`](src/fw/README.md) | The firmware the CPU runs in `lanesim`: takes the image, loads it, runs the steps, reports | Built (`make fw`): text 2,156 B, bss 2,060 B. Run in the machine's tests |
| [`src/uvm/`](src/uvm/README.md) | Tests of the components together | UVM, four levels. Tiles + cluster: 9 of the cluster's 10 row-level tests on real tiles, and the design split over 2 and 3 tiles against its RTL. System: a controller runs the design through the hostlink, 10 tests. 6 planted wiring bugs caught. Machine: `lanesim` with the firmware, judged against the design's RTL in Verilator (64 lanes), row by row: 12 tests on `acc2`, 6 on `acc3`, 2 on `accbug2`, 4 on `mac4`, 0 mismatches. A real tile's `error` reaches the host at both levels. `mac4` is the compiler's 12-bit multiply-accumulate `mac12` (463 LUTs) on 4 tiles; it has no check of its own, so it shows question 1 only. Question 1 is answered for these 4 designs. The four levels also pass at `AW` 11 and 12 (`make regress AW=<n>`), and at 12 with `mac12x6`, whose rows reach the top address bits (2026-12-09) |

## Numbers so far

| | Value | Measured by |
|---|---|---|
| One tile | 1,378 LUTs, 1,715 flip-flops, 9 block RAMs on an AMD 7-series FPGA | Yosys (`make synth` in `src/components/tile/`), 2026-12-05, the same 2026-12-09 |
| Longest path in the tile | 6 gates between registers | Yosys netlist (`make depth` in `src/components/tile/`), 2026-12-05 |
| Clock speed of the tile | 164 to 165 MHz on a Lattice ECP5-85, placed and routed, an estimate | nextpnr (`make fmax` in `src/components/tile/`), 2026-12-05, the same 2026-12-09 |
| Clock speed of the cluster wired to 2 tiles (`system_cluster`) | 152 to 156 MHz, same method | nextpnr (`make fmax-system-cluster` in the main directory), 2026-12-06 |
| Clocks per simulated cycle of the test design, host through the hostlink | 65: 48 running, 17 for host I/O. With the host on the tile's ports: 74, of them 26 for host I/O. The hostlink against a model of the cluster | UVM simulation (`make perf` in `src/components/hostlink/`), 2026-12-05 |
| Clocks per simulated cycle of the test design split over 2 tiles, host through the hostlink on the real cluster | 75: 53 running, 22 for host I/O. With the host on the cluster's ports (`system_cluster`): 92, of them 39 for host I/O. Inside one `RUN` of 100: 54 | UVM simulation (`make perf` in the main directory), 2026-12-05 |
| Clock speed of the system, 2 tiles | `cluster_clk` 152 to 153 MHz, `host_clk` 197 to 221 MHz, same method | nextpnr (`make fmax-system` in the main directory), 2026-12-06 |
| Clock speed of the whole machine, `lanesim`, 2 tiles | `cluster_clk` 158.2 to 158.8 MHz, `host_clk` 90.0 to 92.8 MHz (the CPU sets it), same method. 8,374 LUT4 on the ECP5 | nextpnr (`make fmax-lanesim` in the main directory), 2026-12-09. On 2026-12-06, before the sizes work: 160 to 163 and 88 to 93 MHz |
| The machine loads `acc2` (239 words) and runs 8 steps of 1 cycle | 50,344 host clocks from reset to `done` | UVM simulation (`make ls-sim` in the main directory), 2026-12-09 |
| Clocks per simulated cycle of the whole machine, the CPU as the controller, `acc2` | 3,430 with a `RUN` of 1 per step; 54 inside one `RUN` of 100. Host and cluster clock 10 ns | UVM simulation (`make ls-perf` in the main directory), 2026-12-09 |
| The whole machine on `mac4` (`mac12`, 463 LUTs, over 4 tiles: 378 to 419 instructions each, 64 rows copied per cycle) | 5,254-word image; 445,185 host clocks from reset to `done` for 8 steps of 1 cycle; 19,804 clocks per simulated cycle with a `RUN` of 1 per step, 501 inside one `RUN` of 100; 0 mismatches on seeds 1 and 2 | UVM simulation (`make ls-regress`, `make ls-perf` in the main directory), 2026-12-09 |
| RTL code coverage, line / toggle points hit (a line point is a block, a toggle point one bit in one direction) | tile 91.3 % / 98.8 %; cluster 100.0 % / 97.5 %; hostlink 100.0 % / 99.9 %; cpu 95.0 % / 84.1 % (PicoRV32 not counted). In these four every other point is excluded with its reason in `uvm/coverage_exclude.txt`, and `make coverage` fails on a point neither hit nor excluded. Top level, its own files `src/rtl/*.sv`, every level on every build merged: no line points; toggle 94.8 % hit (3,871 of 4,082), the other 211 excluded with their reasons in `src/uvm/coverage_exclude.txt`; `make coverage` there fails on a point neither hit nor excluded too | Verilator coverage (`make coverage` in each component and in the main directory), `SEED=1`, 2026-12-06; the top level 2026-12-07, the same table again 2026-12-09 |

Not known yet: how fast it runs on a board. The clock speeds are place-and-route estimates, so
there is no speed comparison with a software simulator.

## How large a design fits today

| Limit | Today | From |
|---|---|---|
| Tiles | 16: a tile number is 4 bits in every command | [hostlink](src/components/hostlink/README.md#commands) |
| One tile | 1,024 instructions and 1,024 rows by default. The rows are a build choice: `make AW=<n>` gives 2^n rows and 2^n instructions, n = 10 to 12 (default 10). Every number on this page is of the default unless it names `AW` | [tile](src/components/tile/README.md), [sizes proposal, step 3](docs/proposals/sizes.md#step-3-in-detail-aw-as-a-build-time-choice) |
| What a tile of 4,096 rows holds (`AW` 12) | `mac12x6` (6 copies of `mac12`: 2,803 LUTs, 168 flip-flops) on 2 tiles, nothing forced. Tile 0: 2,616 LUTs, 2,629 instructions, 4,086 of 4,096 rows. Tile 1: 431 LUTs, 432 instructions, 628 rows. 14 rows copied per cycle. At `AW` 10 the same design needs 7 tiles (`scale.py`) | `lsc.py --aw 12 --tiles 2`; `scale.py --aw 10 --tiles 16 --copies 6`, 2026-12-09 |
| The machine on `mac12x6`, `AW` 12 | 9,928-word image; 1,011,420 host clocks from reset to `done` for 8 steps of 1 cycle; 59,648 clocks per simulated cycle with a `RUN` of 1 per step, 2,661 inside one `RUN` of 100 (`scale.py` predicts 880 for the 7 tiles of `AW` 10); 0 mismatches on seeds 1 and 2 | UVM simulation (`make regress AW=12`, `make ls-perf AW=12 LS_DESIGN=mac12x6`), 2026-12-09 |
| Largest design measured | 3,723 LUTs and 224 flip-flops fit, on 12 tiles. 5,575 LUTs do not: they need 17 | `scale.py` in the [compiler](src/components/compiler/README.md#measured-size), 2026-12-06 |
| Why that is below 16 x 1,024 | Rows fill a tile at 640 to 740 LUTs, and logic two tiles need runs on both: 1.9 times the design's LUTs at that size | Same |
| Logic of one flip-flop | Must fit one tile | [compiler](src/components/compiler/README.md#limits) |
| Clocks per simulated cycle | Longest tile program + rows copied between tiles + 16: 957 at 3,723 LUTs | [cluster](src/components/cluster/README.md#timing), `scale.py` |
| Memory per LUT of the design | 75 bits of program and 64 bits of row, in block RAM | [tile](src/components/tile/README.md) |
| The design | One clock. A RAM becomes flip-flops | [compiler](src/components/compiler/README.md#limits) |

A larger design needs changes that are not built: a wider tile field (more than 16 tiles), tile
memories deeper than 4,096 rows, a split that computes less logic twice, a copy of more than one
row per clock, and RAMs kept as RAMs. The first two are planned in [docs/proposals/sizes.md](docs/proposals/sizes.md)
(approved 2026-12-08). Steps 0 to 3 are built and merged (steps 0 and 1 on 2026-12-08, 2 and 3 on
2026-12-15): the build stops on a size that does not fit, and the rows are a build choice of 10
to 12 address bits (`make AW=<n>`, default 10). The firmware is one binary for every `AW`.

## Try it

```bash
tools/setup_tools.sh     # Yosys, Verilator and UVM into ~/tools (about 600 MB, no sudo)
cd src/components/tile
make compile             # a test design becomes a program
make isa-regress         # UVM: random and directed programs on the tile
make regress             # UVM: the test design on the tile against its own RTL, 64 lanes
make help                # every target
```

## Run every check

```bash
make check-quick         # check_repo, lint, size checks, the compiler's pytest, the firmware
make check               # quick, plus every regression
make check-full          # default, plus planted bugs and measurements
```

One table: each step, `pass`, `FAIL` or `skipped`, and seconds. Logs are in `build/checks/`.
Exit code 0 only if nothing failed. Options: `ARGS="--only cluster --keep-going --seed 3"`.
The script is `tools/run_checks.py`. `ARGS="--aw 12"` runs a level for tiles of 4,096 rows
(`AW=12` to every `make` step, logs in `build/aw12/checks/`); the steps that do not depend on
`AW` show as `skipped`.

| Level | Runs |
|---|---|
| quick | `tools/check_repo.py`; `make lint` in every component but the compiler and in the main directory; the compiler's pytest; `make fw`; `make size-checks` (each build-time size check stops a build with a bad value) |
| default | quick, plus `make regress` (and `isa-regress` for the tile) in every component but the compiler and in the main directory |
| full | default, plus `make mutants` in every component but the compiler and in the main directory (there after `make ls-long`: `mac4`'s machine tests at full length), then `make coverage`, then `perf`, `synth`, `depth`, `fmax` where a component has them |

Today the levels have 9, 15 and 46 steps (`python3 tools/run_checks.py --list --level <level>`).
At the full level 2 are `skipped`, targets a component does not have: `perf` in the cluster and
`depth` in the cpu.

The times below were measured from a clean tree (`git clean -xfdq`), `JOBS=2`, on a shared 4-core
machine with 15 GB RAM, when the levels had fewer steps. They are not timed again since.

| Command | Wall-clock time | Measured | Steps then |
|---|---|---|---|
| `make check-quick` | 23 s | 2026-12-06 | 7: no `make fw`, no `make size-checks` |
| `make check` | 28 min (1,689 s) | 2026-12-05 | 13: the same two missing |
| `python3 tools/run_checks.py --level full --jobs 4` | 1 h 42 min (6,136 s), the machine not shared | 2026-12-06 | 38: 35 passed, 3 skipped (`perf` in the cluster, `depth` in the cpu, `synth` in the main directory, which had no such target then). No `make fw`, `make size-checks`, `make ls-long` or `make coverage` |

On 2026-12-06 the planted bugs took 4,547 s of the full level.

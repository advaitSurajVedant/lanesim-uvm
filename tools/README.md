# tools: scripts every component uses

A script lives here only if it works for any component (it takes the module, the file list or the
binary as an argument). A script that knows one component's details stays in that component.

| Tool | What it does | Input | Output |
|---|---|---|---|
| `setup_tools.sh` | Installs Yosys, Verilator (OSS CAD Suite) and the UVM 2017-1.0 sources into `~/tools`. No sudo. Says how to install `riscv64-unknown-elf-gcc`, which the firmware (`make fw`, so every machine test and `make check-quick`) and the cpu's tests need | nothing | `~/tools/` |
| `regress.py` | Runs UVM tests on a built testbench and prints one line per test: pass or fail, mismatches, assertion errors, coverage. `--seed 1,2,3` runs every test once per seed. `--test-args TEST=ARG` gives one test one more argument (`ls_fault_test` its `+FW`); `{seed}` in it is the run's seed. `--check-log <log>` checks one log a perf target wrote: UVM's report summary present, UVM_ERROR 0 and UVM_FATAL 0. | simulator binary, test names | table on stdout, one log per test |
| `synth.sh` | Synthesizes one module for an AMD 7-series FPGA with Yosys and counts LUTs, flip-flops and block RAMs. No timing. | top module, `.f` file list | one line on stdout, `<top>_stat.txt` |
| `fmax.sh` | Places and routes one module for a Lattice ECP5-85 FPGA with nextpnr and prints its clock speed per clock and seed, its slowest path and its cell counts. No I/O pads, so paths to and from ports are not timed. An estimate. | top module, `.f` file list, optional `read_slang` arguments | a few lines on stdout, `<top>_stat.txt`, one `pnr_s<seed>.log` per seed |
| `draw.py` | Draws a block diagram from a short text description, always in the same colors. `--all` redraws every figure in the repository. | `docs/img/<name>.toml` | `docs/img/<name>.svg` |
| `new_component.py` | Creates the folder of a new component from `templates/`: specification, test plan, interface diagram, RTL file list. | component name | `src/components/<component>/` |
| `check_repo.py` | Checks the layout rules: every component has a specification and a test plan, file lists match the files (also `src/rtl/system.f` and `src/rtl/lanesim.f` of the top level), each `src/rtl/*.f` holds the files of every component list it uses in that list's order (`TOP_OMITS` names the one exception: `system.f` has no `hostlink_regs.sv`), every figure has its source, links resolve, no old names. Reads files only. | nothing | list of problems |
| `coverage.py` | Line and toggle coverage of RTL from Verilator's coverage data (`--coverage-line --coverage-toggle`, one data file per test). Merges the files, keeps only the RTL files given, prints hit / total per file, lists every point never hit. Vendored files (`--vendored`) get their own row; files closed in their own component (`--component`) are shown apart, with no target and no holes listed. An optional exclusion file, with one line per entry in `summary.txt` (reason, points excluded, points hit); `--strict` fails on a point neither hit nor excluded, on an entry that excludes nothing and on an entry that matches a hit point. | data files, `.f` file list | table on stdout and `summary.txt`, `holes.txt`, `merged.dat`, annotated sources |
| `depth.py` | Counts gates on the longest path into every register (unit delay). Shows where the critical paths of a pipeline are. Not timing. | top module, `.f` file list, optional RAM stub | table on stdout, `depth.json` |
| `run_checks.py` | Runs every check of the repository at one level and prints one table: each step `pass`, `FAIL` or `skipped`, and seconds. quick: `check_repo.py`, `make lint` everywhere, the compiler's pytest, `make fw`, `make size-checks`. default: quick and every `regress`. full: default, `mutants`, `coverage`, `perf`, `synth`, `depth`, `fmax`. Levels and times: [README](../README.md#run-every-check). `--aw N` passes `AW=N` to every `make` step and shows a step whose folder does not take `AW` (the cpu, the compiler's pytest, `check_repo.py`, `make fw`) and `depth` as `skipped` | `--level`, `--seed`, `--jobs`, `--only`, `--aw` | `build/checks/<step>.log`, `build/checks/summary.txt`; with `--aw N`, `build/awN/checks/` |

Each component's `Makefile` calls these, so the usual way to run them is `make regress`, `make coverage`, `make synth`,
`make depth` and `make fmax` inside the component's folder. The header of each script has the full usage.

`common.mk` is the part every `Makefile` shares (the top level's and each component's): `JOBS`, `TOOLS`,
`UVM_HOME`, `VERILATOR`, `PYTHON`, the OSS CAD Suite `PATH`, `VLT_QUIET`, `need_uvm`, `make help`, the
steps that turn a cpu program into a hex file of the RAM (`CPU_RAM_BYTES`, `need_rv_gcc`, `rv_hex`), and,
for a `Makefile` that sets `TAKES_AW := yes` (all but the cpu's), the `AW` settings: `B`, `AW_VLT`,
`AW_LSC` and `AW_DEF`. Each `Makefile` includes it before its first target.

## Diagram colors

`draw.py` gives every kind of block one color, in every diagram:

| Kind | Color | Used for |
|---|---|---|
| `logic` | white | RTL logic |
| `memory` | blue | RAMs, FIFOs, registers that hold data |
| `control` | gray | control and status |
| `forward` | orange | forwarding |
| `result` | green | a result, and the write of it |
| `check` | pink | anything that decides pass or fail |
| `testbench` | teal | stimulus, drivers, monitors |
| `software` | purple | programs that run on a computer |
| `file` | yellow | files |
| `external` | light gray | outside the component the diagram is about |

A dashed outline means planned, not built yet.

## What stays in a component

| Script | Where | Why it is not here |
|---|---|---|
| `flip_bit.py` | `src/components/tile/uvm/` | Flips one truth-table bit of a tile program. Knows the tile's instruction format. |
| `tile_sdp_ram_stub.sv` | `src/components/tile/syn/` | The timing stand-in for the tile's RAM that `depth.py` swaps in. |
| `cpu_ram_stub.sv` | `src/components/cpu/syn/` | The same for the cpu's RAM, for `make depth-lanesim` in the main directory. |
| `docgen.py` | `src/components/compiler/` | Draws a compiled program as figures. Knows the compiler's output files. |
| `pipeline.py` | `src/components/tile/docs/img/` | The tile's stage-by-stage figure, which `draw.py` cannot draw. It takes its colors from `draw.py`. |

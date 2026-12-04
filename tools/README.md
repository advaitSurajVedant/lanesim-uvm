# tools: scripts every part uses

A script lives here only if it works for any part (it takes the module, the file list or the
binary as an argument). A script that knows one part's details stays in that part.

| Tool | What it does | Input | Output |
|---|---|---|---|
| `setup_tools.sh` | Installs Yosys, Verilator (OSS CAD Suite) and the UVM 2017-1.0 sources into `~/tools`. No sudo. | nothing | `~/tools/` |
| `regress.py` | Runs UVM tests on a built testbench and prints one line per test: pass or fail, mismatches, assertion errors, coverage. | simulator binary, test names | table on stdout, one log per test |
| `synth.sh` | Synthesizes one module for an AMD 7-series FPGA with Yosys and counts LUTs, flip-flops and block RAMs. No timing. | top module, `.f` file list | one line on stdout, `<top>_stat.txt` |
| `depth.py` | Counts gates on the longest path into every register (unit delay). Shows where the critical paths of a pipeline are. Not timing. | top module, `.f` file list, optional RAM stub | table on stdout, `depth.json` |

Each part's `Makefile` calls these, so the usual way to run them is `make regress`, `make synth`
and `make depth` inside the part's folder. The header of each script has the full usage.

## What stays in a part

| Script | Where | Why it is not here |
|---|---|---|
| `flip_bit.py` | `tile/uvm/` | Flips one truth-table bit of a tile program. Knows the tile's instruction format. |
| `tile_sdp_ram_stub.sv` | `tile/syn/` | The timing stand-in for the tile's RAM that `depth.py` swaps in. |
| `docgen.py` | `compiler/` | Draws a compiled program as figures. Knows the compiler's output files. |

# compiler test plan

What the compiler must do, and the test that checks each point. The spec is [`../README.md`](../README.md).

```bash
cd compiler
python3 -m pytest            # everything
python3 -m pytest -k banks   # one file or one test by name
```

Status: 328 of 328 tests passed on 2026-12-04.

## Why pytest and not UVM

UVM checks RTL in a simulator. The compiler has no RTL: it is a Python program that reads a
netlist and writes a file. So its tests are Python too, and pytest is the usual test runner
for Python (cocotb, FuseSoC and Edalize test themselves with it). The place where the compiler
and the tile are checked together is the tile's design-level UVM tests, which run compiled
programs on the tile ([`../../tile/uvm/README.md`](../../tile/uvm/README.md)).

## Requirements

| ID | The compiler must | Test | Needs Yosys |
|---|---|---|---|
| C1 | Put every instruction field at the bit position the tile defines, and read it back the same way | `test_isa.py`: `test_each_field_is_where_the_spec_puts_it`, `test_decode_undoes_encode` | no |
| C2 | Use the same row address width, opcodes and field order as `tile/rtl/tile_pkg.sv` | `test_isa.py`: `test_format_matches_the_tile_package` | no |
| C3 | Model the instruction set correctly in software (the self-check depends on it): a LUT is a table lookup in every lane, `EDGE` swaps the two rows of a flip-flop, `NOP` does nothing, an unknown opcode or a missing `EDGE` is an error | `test_isa.py`: `test_lut_eval_is_a_table_lookup_in_every_lane`; `test_model.py` | no |
| C4 | Make a LUT that feeds a flip-flop write the flip-flop's next row directly | `test_compile.py`: `test_a_lut_that_feeds_a_flip_flop_writes_its_next_row` | no |
| C5 | Add one copy instruction for a flip-flop fed by an input or by another flip-flop | `test_compile.py`: `test_a_flip_flop_fed_by_an_input_or_another_flip_flop_gets_a_copy` | no |
| C6 | Tell the host to read outputs as they were before the clock edge | `test_compile.py`: `test_outputs_are_read_as_they_were_before_the_edge` | no |
| C7 | Order the program so every LUT runs after the LUTs it reads, and end it with `EDGE` | `test_compile.py`: `test_luts_run_after_the_luts_they_read` | no |
| C8 | Read constant inputs from a constant row | `test_compile.py`: `test_constant_inputs_read_a_constant_row` | no |
| C9 | With `--latency N`, keep every read at least N slots after the write it needs | `test_compile.py`: `test_latency_keeps_reads_away_from_writes` | no |
| C10 | Refuse what it cannot compile, with a message: a combinational loop, a net with no driver, more instructions than program memory, more rows than the state memory, more than one clock | `test_compile.py`: the four `..._is_an_error` tests; `test_designs.py`: `test_two_clocks_are_refused` | one of five |
| C11 | Keep the tile's bank rule in every program, adding copies where a LUT would read two rows of one memory bank | `test_banks.py`: 300 random netlists, each also compared with its netlist for 20 cycles; one directed case | no |
| C12 | Compile the example designs so that the program matches the netlist for 200 random cycles on 64 lanes | `test_designs.py`: `test_design_compiles_and_matches_its_netlist` (3 designs) | yes |
| C13 | Write the output files in the documented format | `test_designs.py`: `test_output_files` | yes |
| C14 | Work from the command line and report both self-checks | `test_designs.py`: `test_command_line` | yes |

## How the tests are built

| File | What is in it |
|---|---|
| `netgen.py` | `make()` builds a small netlist by hand. `random_netlist()` builds a random one: 1 to 12 inputs, 0 to 20 flip-flops, 1 to 120 LUTs |
| `test_isa.py`, `test_model.py` | The instruction format and the software model, with no netlist at all |
| `test_compile.py`, `test_banks.py` | Hand-built and random netlists through `compile_netlist()`. No Yosys |
| `test_designs.py` | Verilog from `tile/uvm/designs/` through Yosys and the whole compiler. Skipped if Yosys is missing |

Every compiled program in these tests gets the same two checks the command line runs:
`bank_violations()` must be empty, and `model.check()` (program model against netlist model, on
random inputs) must find no mismatch.

## Not tested here

| What | Where it is checked instead |
|---|---|
| `design_map_pkg.sv` and `ref_lanes.sv` are correct SystemVerilog | The tile's design-level UVM testbench compiles and uses them |
| The program runs correctly on the real tile | The tile's design-level UVM tests |
| `docgen.py` (figures for design reviews) | Not checked |

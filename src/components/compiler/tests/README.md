# compiler test plan

What the compiler must do, and the test that checks each point. The spec is [`../README.md`](../README.md).

```bash
cd compiler
python3 -m pytest            # everything
python3 -m pytest -k banks   # one file or one test by name
```

Status, 2026-12-15: 666 passed, 5 skipped in 39 s (`python3 -m pytest -q`, Yosys 0.71, Verilator 5.055). Before `aw` in `map.json` and the checks against the image's readers (C42, C43, and the row word's layout in C36): 657 passed, 5 skipped in 52 s. Before the `--aw` tests (C38 to C41): 618 passed, 5 skipped in 34 s. Before the image version 2 (C35 to C37): 607 passed, 5 skipped in 42 s. The 5 skipped are
random netlists of `test_image.py` (2) and `test_flops.py` (3) with one cone too large for a tile. Before the
checks against the firmware's limits (C33, C34): 600 passed, 5 skipped. Before the flip-flop map: 545 passed, 2 skipped. Before the image: 507 of 507. Checked on
2026-12-05: `--tiles 1` writes the same 10 files, byte for byte, as the compiler without the split: the accumulator
built by both into `src/components/tile/build/cmp`, then `diff -r build/cmp_before build/cmp` printed nothing.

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
| C2 | Use the same row address width, opcodes and field order as `src/components/tile/rtl/tile_pkg.sv`; the width is the package's default, the `AW` it takes when the build does not set `LANESIM_AW` | `test_isa.py`: `test_format_matches_the_tile_package` | no |
| C3 | Model the instruction set correctly in software (the self-check depends on it): a LUT is a table lookup in every lane, `EDGE` swaps the two rows of a flip-flop, `NOP` does nothing, an unknown opcode or a missing `EDGE` is an error | `test_isa.py`: `test_lut_eval_is_a_table_lookup_in_every_lane`; `test_model.py` | no |
| C4 | Make a LUT that feeds a flip-flop write the flip-flop's next row directly | `test_compile.py`: `test_a_lut_that_feeds_a_flip_flop_writes_its_next_row` | no |
| C5 | Add one copy instruction for a flip-flop fed by an input or by another flip-flop | `test_compile.py`: `test_a_flip_flop_fed_by_an_input_or_another_flip_flop_gets_a_copy` | no |
| C6 | Tell the host to read outputs as they were before the clock edge | `test_compile.py`: `test_outputs_are_read_as_they_were_before_the_edge` | no |
| C7 | Order the program so every LUT runs after the LUTs it reads, and end it with `EDGE` | `test_compile.py`: `test_luts_run_after_the_luts_they_read` | no |
| C8 | Read constant inputs from a constant row | `test_compile.py`: `test_constant_inputs_read_a_constant_row` | no |
| C9 | With `--latency N`, keep every read at least N slots after the write it needs; default 4 | `test_compile.py`: `test_latency_keeps_reads_away_from_writes`. Every other test compiles with the default | no |
| C10 | Refuse what it cannot compile, with a message: a combinational loop, a net with no driver, more instructions than program memory, more rows than the state memory, more than one clock | `test_compile.py`: the four `..._is_an_error` tests; `test_designs.py`: `test_two_clocks_are_refused` | one of five |
| C11 | Keep the tile's bank rule in every program, adding copies where a LUT would read two rows of one memory bank | `test_banks.py`: 300 random netlists, each also compared with its netlist for 20 cycles; one directed case | no |
| C12 | Compile the example designs so that the program matches the netlist for 200 random cycles on 64 lanes | `test_designs.py`: `test_design_compiles_and_matches_its_netlist` (4 designs: the 3 in `src/components/tile/uvm/designs/` and `designs/mac/mac12.v`, a 12-bit multiply-accumulate of 463 LUTs, 464 instructions) | yes |
| C13 | Write the output files in the documented format, with the latency used in `map.json` and `design_map_pkg.sv` | `test_designs.py`: `test_output_files` | yes |
| C14 | Work from the command line and report both self-checks | `test_designs.py`: `test_command_line` | yes |
| C15 | Split by sink: each flip-flop and output bit goes into the current tile with its whole cone, tiles fill in netlist order, unused tiles get a program of one `EDGE` | `test_split.py`: `test_each_sink_goes_to_a_tile_with_its_cone_and_tiles_fill_in_order`, `test_unused_tiles_get_a_program_that_only_ends_the_run` | no |
| C16 | Give a flip-flop read by another tile a mailbox row there and one exchange entry, from its current row to the mailbox | `test_split.py`: `test_a_flip_flop_read_by_another_tile_gets_a_mailbox_and_one_entry` | no |
| C17 | Start every mailbox with the starting value of its flip-flop | `test_split.py`: `test_a_mailbox_starts_with_the_value_of_its_flip_flop` | no |
| C18 | Write an input bit read by several tiles to each of them | `test_split.py`: `test_an_input_read_by_two_tiles_is_written_to_both` | no |
| C19 | Read an output bit from the tile that owns its sink, as it was before the clock edge | `test_split.py`: `test_an_output_is_read_from_the_tile_that_owns_its_sink_as_it_was_before_the_edge` | no |
| C20 | Refuse a design that needs more tiles than `--tiles`, and a sink whose cone alone does not fit one tile | `test_split.py`: `test_a_design_that_needs_more_tiles_than_the_cluster_has_is_an_error`, `test_a_sink_that_does_not_fit_one_tile_is_an_error`; `test_designs.py`: `test_command_line_refuses_a_design_too_big_for_the_cluster` | one of three |
| C21 | Count stalls by the cluster's rule and order the table so it has no more stalls than before, keeping every entry | `test_split.py`: `test_the_exchange_lag_is_the_one_in_the_cluster_package` (`XCHG_LAG` against `cluster_pkg.sv` and `tile_pkg.sv`), `test_stalls_follow_the_rule_a_read_waits_for_a_write_to_its_tile`, `test_ordering_never_adds_stalls_and_keeps_every_entry` (40 random tables), `test_ordering_puts_a_lone_entry_where_it_costs_least` | no |
| C22 | Split so that the cluster (every tile's program, then the exchange) matches the netlist, every tile keeps the bank rule and its limits, and the table keeps both table rules | `test_split.py`: 120 random netlists on tiles of 64 to 96 rows and 32 to 64 instructions (room for the NOPs of latency 4), 20 cycles each; `test_most_random_netlists_are_split_over_several_tiles`; `test_designs.py`: `test_design_split_over_tiles_matches_its_netlist` (the accumulator over 2 and 3 tiles, 200 cycles) | for the designs |
| C23 | Write the cluster's files in the documented format, with the latency used, and work from the command line with `--tiles` | `test_designs.py`: `test_split_output_files`, `test_command_line_split` | yes |
| C24 | Measure how large a design splits over the cluster: two copies of `mac` on two tiles with rows copied and the clocks per simulated cycle, and the compiler's reason when a design does not fit | `test_scale.py`: `test_two_copies_split_and_copy_rows`, `test_too_large_says_why` | yes |
| C25 | Write an image (`image.hex`) whose sections equal the split's files and map: every tile's program and first flip-flop row, the table (2 load words per entry), the starting rows, the input rows (together per input bit, the first marked) and the output rows (checks marked) | `test_image.py`: `test_the_image_of_a_split_equals_its_files_section_by_section`, `test_random_splits_give_images_equal_to_their_files` (30 random netlists), `test_rows_of_one_input_bit_are_together_and_the_first_is_marked`, `test_a_single_tile_program_gets_an_image_with_one_tile_and_no_table` | no |
| C26 | End the image with the firmware's sum of every word before it; any one changed word changes it | `test_image.py`: `test_the_sum_is_a_rotation_by_5_and_an_add`, `test_changing_any_one_word_changes_the_sum`, `test_the_order_of_words_matters_to_the_sum` | no |
| C27 | Keep the format table in `../README.md` and the code in step | `test_image.py`: `test_the_format_table_in_the_readme_matches_the_code` | no |
| C28 | Write the image from the command line, with 1, 2 and 3 tiles | `test_image.py`: `test_command_line_writes_the_image_of_the_accumulator` | yes |
| C29 | List every flip-flop on its home tile (first row of its pair, starting value) and every mailbox copy of it, so that the current row and every mailbox hold the netlist's value before the first cycle and after each one | `test_flops.py`: `test_the_map_lists_every_flip_flop_on_its_home_tile_and_every_mailbox_copy`, `test_random_splits_keep_every_flip_flop_and_mailbox_where_the_map_says` (40 random netlists, 10 cycles), `test_one_tile_lists_every_flip_flop_and_no_mailbox` | no |
| C30 | Give a flip-flop a reference name only if its name is public and made of identifiers, dots and `[index]`; write the list into `map.json`, `design_map_pkg.sv`, `cluster_map_pkg.sv` and `ff_vec` of `ref_lanes.sv` (0 and not compared otherwise) | `test_flops.py`: `test_a_flip_flop_gets_a_reference_only_with_a_public_rtl_name` (10 names), `test_the_packages_hold_the_flip_flops_and_mailboxes_of_a_split` | no |
| C31 | Name each bit with the index the RTL declares: a range that does not start at 0, an ascending range, a submodule's register | `test_flops.py`: `test_names_take_the_index_the_rtl_declares` (`designs/ranges/ranges.v`) | yes |
| C32 | Make `ff_vec` of `ref_lanes.sv` equal the netlist's flip-flops in a real simulator, and stop the build, naming the flip-flop, when a name is not one bit in the RTL | `test_flops.py`: `test_ff_vec_in_verilator_follows_the_netlist_flip_flop_by_flip_flop` (`ranges` and the checked accumulator, 4 lanes, 24 cycles), `test_a_name_that_is_not_one_bit_in_the_rtl_stops_the_build_with_the_name` (`designs/ranges/packed2d.v`) | Yosys and Verilator |
| C33 | Refuse, before writing any file, an image with more input rows or more output rows than the firmware keeps (256 each, `src/fw/main.c`), and a tile above the 10 tile bits or a field above the 16 field bits of a row word | `test_image.py`: `test_input_rows_up_to_the_firmware_s_limit_and_no_more`, `test_output_rows_up_to_the_firmware_s_limit_and_no_more` (256 accepted, 257 refused), `test_a_refused_image_writes_no_file`, `test_a_tile_above_the_row_word_s_tile_bits_is_an_error` | no |
| C34 | Refuse a split that needs more exchange entries than `--xchg-depth` (default 2^`AW`, 1,024 at `AW` 10), and keep the tile bits, the table depth and the default of `--tile-instr` equal to the hardware's (`TW` and `DEFAULT_XCHG_DEPTH` in `cluster_pkg.sv`, the default of `XCHG_DEPTH` in `cluster.sv`, `DEFAULT_PROG_DEPTH` in `tile_pkg.sv`) | `test_split.py`: `test_a_design_that_needs_more_exchange_entries_than_the_table_holds_is_an_error` (at the limit accepted, one less refused), `test_the_tile_bits_and_the_table_depth_are_the_cluster_s`; `test_designs.py`: `test_command_line_refuses_a_table_deeper_than_xchg_depth` | one of three |
| C35 | Start the image with `LSM2` and the sizes word in the layout of `SIZES`: tiles 10:0, `AW` 15:12, log2 of the program depth 20:16, log2 of the table depth 28:24, the log2 rounded up; the default machine with 2 tiles gives `0x0A0AA002` | `test_image.py`: `test_the_sizes_word_of_the_default_machine_with_2_tiles_is_the_spec_s_example`, `test_each_field_of_the_sizes_word_is_where_the_table_puts_it`, `test_a_depth_takes_its_log2_rounded_up`, `test_the_image_starts_with_the_mark_and_its_sizes_word` | no |
| C36 | Write each copy entry as its two load words (source row 15:0 and tile 25:16, then destination), in table order, at the positions of `cluster_pkg` (`XL_*`); a tile above 15 and a field above 0x7FF keep every bit | `test_image.py`: `test_a_copy_entry_gives_its_source_word_then_its_destination_word`, `test_the_table_section_holds_two_words_per_entry_in_table_order`, `test_a_tile_above_15_and_a_field_above_0x7ff_fit_a_row_word_and_an_entry_word`; `test_split.py`: `test_the_tile_bits_and_the_table_depth_are_the_cluster_s` (the `XL_*` positions), `test_a_copy_entry_half_has_the_layout_of_the_image_s_row_word` (`XL_*` against the row word's tile and field) | no |
| C37 | Refuse a sizes word that cannot hold the machine: a depth above 2^18 or below 2, more than 1,024 tiles, an `AW` outside 10 to 14; from the command line before any file is written | `test_image.py`: `test_depths_up_to_2_to_the_18_and_no_more`, `test_tiles_and_aw_outside_their_ranges_are_errors`, `test_command_line_refuses_a_depth_above_2_to_the_18_before_it_writes_anything` (`--tile-instr` and `--xchg-depth`) | no |
| C38 | Follow `--aw` at 12 and 14: the row field, instruction and `prog.hex` widths of the README's table; encode and decode every field; keep the top address bit of a row field (the last row, the first row of the upper half), in `prog.hex` and as an `RW`-bit SystemVerilog literal; model a program on rows of the upper half | `test_aw.py`: `test_the_sizes_follow_aw`, `test_decode_undoes_encode_at_aw` (500 random words), `test_a_row_field_with_the_top_address_bit_set_keeps_it`, `test_the_model_reads_and_writes_rows_in_the_upper_half` | no |
| C39 | Write `AW` and the depths 2^`AW` into the sizes word, and give the default sizes word back after another `AW` | `test_aw.py`: `test_the_sizes_word_carries_aw_and_its_depths`, `test_the_default_sizes_word_is_back_after_the_fixture` | no |
| C40 | Compile at `AW` 12 and 14 so that each program matches its netlist, also with rows above half the tile; split with an exchange table of 2^`AW` entries | `test_aw.py`: `test_random_netlists_compile_and_match_at_aw` (10 random netlists, 20 cycles), `test_a_design_with_rows_above_half_the_tile_compiles_and_matches` (2^`AW`/8 + 64 LUTs), `test_split_tiles_take_aw_rows_and_the_exchange_aw_entries` | no |
| C41 | Compile from the command line with `--aw 12` on 1 and 2 tiles: 22-digit `prog.hex` lines, `AW` 12 in the image's sizes word, 13-bit fields in the packages, both self-checks passed; refuse an `AW` outside 10 to 14 before writing any file | `test_aw.py`: `test_command_line_with_aw_12_writes_wider_files_and_checks_them`, `test_command_line_refuses_an_aw_outside_10_to_14` | one of two |
| C42 | Write `aw` into `map.json`, the design's, the cluster's and every tile's; in `docgen.py`, take the `AW` from `map.json`, refuse a `--aw` that differs from it, and refuse a `--aw` outside 10 to 14 as `lsc.py` does | `test_aw.py`: `test_both_maps_say_the_aw`, `test_docgen_takes_the_aw_from_map_json_and_refuses_another`, `test_docgen_refuses_an_aw_outside_10_to_14` | no |
| C43 | Agree with the image's readers on the mark, the row limits and the sizes word: `LS_MARK`, `LS_MAX_IN` and `LS_MAX_OUT` in `src/fw/main.c`, `LS_SZ_*` in `src/fw/lanesim.h`, `SZ_*` in `src/rtl/system_pkg.sv` and `SIZES_TILES_MASK` in `src/uvm/system_cluster/flip_entry.py` against `image.py`; read a sizes word back field by field. Any one file changing alone makes it fail | `test_image.py`: `test_the_firmware_takes_the_mark_and_the_row_limits_image_py_checks`, `test_the_firmware_the_rtl_and_flip_entry_read_the_sizes_word_as_image_py_writes_it` | no |

## How the tests are built

| File | What is in it |
|---|---|
| `netgen.py` | `make()` builds a small netlist by hand. `random_netlist()` builds a random one: 1 to 12 inputs, 0 to 20 flip-flops, 1 to 120 LUTs |
| `test_isa.py`, `test_model.py` | The instruction format and the software model, with no netlist at all |
| `test_compile.py`, `test_banks.py` | Hand-built and random netlists through `compile_netlist()`. No Yosys |
| `test_split.py` | Hand-built and random netlists through `split.split()`. No Yosys |
| `test_image.py` | Hand-built, random and real designs through `split.write_all()` and the command line. Its own reader of the image, written from the README's table |
| `test_designs.py` | Verilog from `src/components/tile/uvm/designs/` through Yosys and the whole compiler, split and not. Skipped if Yosys is missing |
| `test_aw.py` | The format, the model, the sizes word, compiled and split netlists and the command line at `AW` 12 and 14. A fixture sets `isa.set_aw()` and puts the default back |
| `test_flops.py` | The flip-flop map on hand-built and random netlists; with Yosys and Verilator, `designs/ranges/` and a 4-lane testbench of `ref_lanes.sv` built in a temporary directory. Skipped without them |
| `designs/mac/` | `mac.v`, `mac12.v` (C12); `mac12x6.v`, 6 copies of `mac12` side by side as `scale.py`'s `many_v(6)` writes them, compiled by no test here: the machine's tests run it at `AW` 12 ([`../../../uvm/README.md`](../../../uvm/README.md)) |

Every compiled program in these tests gets the same two checks the command line runs:
`bank_violations()` must be empty, and `model.check()` (program model against netlist model, on
random inputs) must find no mismatch. Every split gets the three the command line runs with
`--tiles`: the bank check on every tile, `split.table_violations()` and `split.check()`.

## Not tested here

| What | Where it is checked instead |
|---|---|
| `design_map_pkg.sv` and `ref_lanes.sv` are correct SystemVerilog | The tile's design-level UVM testbench compiles and uses them; C32 builds both in Verilator |
| The program runs correctly on the real tile | The tile's design-level UVM tests |
| `docgen.py` (figures for design reviews) | Not checked |
| `cluster_map_pkg.sv`, `xchg.hex` and the split programs run correctly on the cluster and its tiles | The design-level UVM tests of tiles + cluster at the top level ([`../../uvm/README.md`](../../../uvm/README.md)) |
| The image runs correctly on the machine | The pin-level tests of `lanesim` at the top level ([`../../../uvm/README.md`](../../../uvm/README.md)) |
| With `--tiles 1` every output file is byte-identical to the compiler without the split | A diff of two builds, recorded under Status |

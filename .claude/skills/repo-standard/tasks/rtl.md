# Write or change RTL

Model files: `src/components/tile/rtl/tile_execute.sv` (a module), `src/components/tile/rtl/tile.sv` (a top level that only
connects), `src/components/tile/rtl/tile_pkg.sv` (a package).

## Files

- One module per file. File name = module name = `<component>_<what>.sv`.
- `rtl/<component>.f` lists every file in compile order, package first. Makefiles and tools read it.
- Shared types and constants go in `<component>_pkg.sv`. Modules `import <component>_pkg::*;` in the header.

## Each module

- Header comment: what the module does, in the words of the specification, then the stages or
  states it holds. No history ("was", "used to", version names).
- Ports: `clk`, `rst_n` first, then grouped by where they go, one comment per group.
- A signal between modules carries the name of the stage or block that drives it (`dec2_valid`).
  Keep that name on both sides, and connect with `.name(name)`.
- `logic` everywhere. `always_ff` for registers, `always_comb` for logic. No latches.
- Control registers have a reset (`rst_n`, active low, asynchronous). Datapath registers that
  only matter under a valid bit have none; say so in a comment.
- Widths are explicit: size casts (`2'(k)`), no implicit truncation.
- Parameters for anything a testbench must vary (sizes; one bit per path for planted bugs).
- A top-level module has no logic of its own.

## Checks

1. `make lint` in the component (Verilator `-Wall`).
2. A change that must not alter behavior (a split, a rename): prove old = new with Yosys before
   any simulation. Recipe: read both with `read_slang`, flatten, cut the RAMs with the component's
   stub in `syn/`, `equiv_make`, `equiv_simple`, `equiv_induct`, `equiv_status -assert`. Then
   plant one wrong wire and confirm the proof fails.
3. `make synth` and `make depth` if area or the longest path could have moved. Put new numbers
   in the component's README with the command.
4. Update the component's README where the interface or the module table changed.

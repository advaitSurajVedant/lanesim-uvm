# UVM: environment, test, coverage, assertion

Model: the tile's instruction-level environment, `tile/uvm/isa/`. Copy its shape.

## Layout of one environment

```
<part>/uvm/README.md            the test plan
<part>/uvm/<part>_if.sv         the interface
<part>/uvm/sva/<part>_sva.sv    assertions, bound into the DUT with `bind`
<part>/uvm/<env>/agent/         item, driver, monitor, agent, agent cfg
<part>/uvm/<env>/env/           scoreboard, reference model, coverage, env
<part>/uvm/<env>/seq/           sequences; virtual sequences end in _vseq
<part>/uvm/<env>/tests/         a base test, then one class per test
<part>/uvm/<env>/<env>_uvm_pkg.sv, <env>_tests_pkg.sv, tb_<env>_top.sv
```

One class per file. The package files `include` them.

A part's environment tests only the RTL in that part's folder. A neighbour part is played by a
model or a responder in the testbench. A test that needs another part's RTL belongs in the
top-level `uvm/`, on `rtl/system.sv` (same layout, `uvm/<env>/`, built by the top-level
`Makefile`; model: `uvm/system/`).

## Rules

- A test is named `<env>_<what>_test` and extends the base test. It only picks a sequence and
  sets knobs. Stimulus lives in sequences.
- The reference the scoreboard compares with must be independent of the DUT: a small model
  written from the specification, or another simulator. Say which in the test plan.
- Monitors never drive.
- The scoreboard prints the lines `tools/regress.py` reads (its header lists them):
  `simulated cycles`, `lanes passed N / M`, `mismatches`, `check failures`, `coverage`.
- Assertions report through a `<PART>_SVA_ERR` macro that calls `uvm_error` with an id ending in
  `_SVA`, so they count in the summary and the run continues.
- Coverage: covergroups sampled from the monitor's observations. One closure test runs
  everything and fails below 100%.
- Planted bugs: a DUT parameter with one bit per feature. A `make mutants` target builds each
  and runs `tools/regress.py --expect-mismatch`.
- Knobs come from plusargs (`+PROGS`, `+RUNS`, `+SEED`). No edits to rerun with another seed.
- Verilator: `--timing`, `+define+UVM_NO_DPI`, and the `skip_name_check` class from the model.

## Adding one test

1. Sequence in `seq/`, test class in `tests/`, both included in the package file.
2. Add the test name to the list in the part's `Makefile` (the top-level `Makefile` for `uvm/`).
3. Add or update its row in `uvm/README.md`: requirement, test, coverage, checked by.
4. Lint the testbench build. Run it when the owner asks or the stage calls for a result, and
   record the result in the Status table with the date.

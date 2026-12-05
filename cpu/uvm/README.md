# cpu test plan

**What the cpu must do, which test shows it, and what decides pass or fail.** All testing is UVM.
The specification is [../README.md](../README.md).

The tests verify this repository's wrapper: the RAM, the address decode, the status registers,
the external bus and the faults. The core, PicoRV32, is verified upstream and is not verified
again here. There is no model of the instruction set. One test runs a program that checks the
core's own results, as a smoke test of the core as configured, not as verification of RV32I.

## How correctness is decided

| Level | What runs | The cpu's behaviour is compared with | Why that is trusted |
|---|---|---|---|
| Wrapper (`cpu/`) | Test programs on the core; the external bus answered by a responder with waits; resets | A model of the memory map. It sees every request the core makes on its memory interface (a probe inside `cpu`) and predicts, clock by clock, what the wrapper must do with it | The model is written from the specification's memory map and transfer rules, and knows nothing of the wrapper's RTL. Its RAM starts from the same hex file as the cpu's RAM |
| Core | `cpu_selfcheck_test`: a program that computes known results and ends in `pass` or `fail` | The program's own expected values | A smoke test of the core as configured. The core is verified upstream with riscv-formal |

![The UVM environment](../docs/img/tb.svg)

| Component | Job |
|---|---|
| Program | C or assembly in `prog/`, built with `riscv64-unknown-elf-gcc` into a hex file under `build/`. The testbench loads it into the cpu's RAM through the hierarchy, in reset |
| Bus responder | Plays the external bus. A memory of its own; answers each transfer after 0 to N clocks (knobs). A sequence may preset its words: the programs read their knobs from it |
| Core monitor | Passive. Every clock: the core's request (`mem_valid`, address, data, byte enables, fetch or data), the answer the wrapper gave (`mem_ready`, read data) and the core's `trap`. Probes inside `cpu` |
| Pin monitor | Passive. Every clock: the external bus and the status pins |
| Model and scoreboard | Predicts and compares, below |
| Coverage | Sampled from what the monitors saw |

The scoreboard pairs the two monitors' reports of each clock. For the request seen in that clock
the model predicts:

1. **The answer.** RAM, status, value, unmapped: `ready` in the same clock. External: `ready`
   equal to `bus_ready`.
2. **The read data, when `ready`.** RAM: the model's word. Status and value: the model's
   registers. External: `bus_rdata` of that clock. Unmapped: 0.
3. **The bus.** External request: `bus_valid` high with the core's address, data and byte
   enables, every clock until `ready`. Any other request, or none: `bus_valid` low.
4. **The state after the clock.** A RAM write updates the model's RAM with the byte enables.
   A status or value write updates the model's registers. An unmapped access or the core's
   `trap` sets the model's `fault`. The pins in the next clock must equal the model's registers.

A difference in any of these is a mismatch. `rst_n` low resets the model's registers, not its RAM,
and drops a request in progress. So every RAM write, every read, every bus transfer and every
change of a pin is checked in the clock it happens.

## Requirements

| # | The cpu must | Test | Coverage | Checked by |
|---|---|---|---|---|
| C1 | Read and write the RAM with byte enables, over the whole RAM, with no wait | `cpu_ram_test`: words, halves, bytes, signed and unsigned, from the end of the program to the last word; the whole RAM read back, program included; the word after the RAM | Region x read or write x byte enables (RAM) | Scoreboard; the program's own compare |
| C2 | Make exactly one bus transfer per external request, held until `bus_ready` | `cpu_ext_test`: words, halves, bytes at random external addresses, back to back, with 0 waits, then 1, then random 0 to 20 | Region x read or write x byte enables (external); wait length 0, 1, 2-5, 6-20 | Scoreboard; `a_bus_hold`, `a_bus_ext_only` |
| C3 | Set the status pins and `value` from the program, read them back | `cpu_status_test`: every status pattern, `value` by word, half and byte, read back | Region x read or write x byte enables (status, value) | Scoreboard; `a_pins_cause` |
| C4 | Answer an unmapped access with 0 and set `fault` | `cpu_fault_test`: unmapped reads and writes at 5 addresses, each in its own run | Fault cause: unmapped read, unmapped write | Scoreboard; `a_fault_cause` |
| C5 | Set `fault` when the core traps | `cpu_fault_test`: an illegal instruction, a misaligned load, a misaligned store, a misaligned jump target | Fault cause: illegal instruction, misaligned access | Scoreboard; `a_fault_cause` |
| C6 | Come out of reset with every pin low and run again | `cpu_reset_test`: reset while idle (after a trap), during a RAM access, during a waiting external transfer; each run after it ends in `pass`. `cpu_fault_test`: a clean run after each fault | Reset while idle, during a RAM access, during a waiting external transfer | Scoreboard; `a_reset_quiet`, `a_fault_cause` |
| C7 | Run RV32I programs with the core as configured (smoke test, not ISA verification) | `cpu_selfcheck_test`: arithmetic, logic, shifts, compares, branches, jumps, calls, loads and stores of every width and sign; ends in `pass` or `fail` | Instruction fetch against data access, per region | The program's result (`pass` expected); scoreboard |
| C8 | Reach 100% of the coverage model | `cpu_closure_test`: every program and knob above in one simulation | All covergroups | The test fails below 100% |

`cpu_smoke_test` runs a short program that sets `value` and ends in `pass`: the environment works.

## Do the tests fail when they should?

`BUGS` is a parameter of `cpu`, one bit per planted bug (`BUG_*` in `rtl/cpu_pkg.sv`). All are in
the wrapper; the core is never changed. The default, 0, is the cpu as specified. `make mutants`
builds each one and runs two tests on it. Both must catch it with a scoreboard mismatch.

| `BUGS` | Planted problem | Tests | Result |
|---|---|---|---|
| `0000001` | The RAM's byte enables in the wrong order | `cpu_ram_test`, `cpu_selfcheck_test` | Not run yet |
| `0000010` | An external read returns the RAM's read data | `cpu_ext_test`, `cpu_reset_test` | Not run yet |
| `0000100` | `bus_valid` only in the first clock of a waiting transfer | `cpu_ext_test`, `cpu_reset_test` | Not run yet |
| `0001000` | A status write also writes `value` | `cpu_status_test`, `cpu_smoke_test` | Not run yet |
| `0010000` | An unmapped access does not set `fault` | `cpu_fault_test`, `cpu_ram_test` | Not run yet |
| `0100000` | The RAM is decoded from address bits 31:30 only: unmapped addresses below `0x4000_0000` reach the RAM | `cpu_ram_test`, `cpu_fault_test` | Not run yet |
| `1000000` | `fault` does not follow the core's trap | `cpu_fault_test`, `cpu_reset_test` | Not run yet |

## Status

| Date | Code | Result |
|---|---|---|
| 2026-12-05 | UVM skeleton: bus responder, both monitors, a scoreboard that counts | `cpu_smoke_test` passed (`make sim`, seed 1): 180 clocks, the run ended in `pass`. No model yet |

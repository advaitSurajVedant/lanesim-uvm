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
| Wrapper (`src/components/cpu/`) | Test programs on the core; the external bus answered by a responder with waits; resets | A model of the memory map. It sees every request the core makes on its memory interface (a probe inside `cpu`) and predicts, clock by clock, what the wrapper must do with it | The model is written from the specification's memory map and transfer rules, and knows nothing of the wrapper's RTL. Its RAM starts from the same hex file as the cpu's RAM |
| Core | `cpu_selfcheck_test`: a program that computes known results and ends in `pass` or `fail` | The program's own expected values | A smoke test of the core as configured. The core is verified upstream with riscv-formal |

![The UVM environment](../docs/img/tb.svg)

| Class | Job |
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
| C1 | Read and write the RAM with byte enables, over the whole RAM, with no wait | `cpu_ram_test` (`prog/cpu_ram.S`): from the end of the program to the last word, words (`sw`, `lw`), then each word as two halves (`sh`; `lw`, `lh`, `lhu`), then as four bytes (`sb`; `lw`, `lb`, `lbu`); every word of the RAM read, program included; the word after the RAM | Region x read or write x byte enables (RAM) | Scoreboard (every access); the program's own compare; `a_internal_now` |
| C2 | Make exactly one bus transfer per external request, held until `bus_ready` | `cpu_ext_test` (`prog/cpu_ext.c`): 100 random words, halves and bytes at random addresses from `0x8001_0000` up, each stored and loaded back signed and unsigned; four stores then four loads back to back; a function copied to the bus and run there. Four runs: 0 waits, 1 wait, 0 to 20 waits (one transfer in four without a wait), 6 to 20 waits | Region x read or write x byte enables (external); waits 0, 1, 2-5, 6-20 x read or write; fetch from the bus | Scoreboard; the responder's bus rule check; `a_bus_hold`, `a_bus_ext_only`, `a_bus_every_ext` |
| C3 | Set the status pins and `value` from the program, read them back | `cpu_status_test` (`prog/cpu_status.c`): all 8 status patterns; status by half and byte, and stores to its bytes 1 to 3 that must change nothing; `value` by word, halves and bytes, read back at every width | Region x read or write x byte enables (status, value) | Scoreboard (pins every clock); `a_status_cause`, `a_value_cause` |
| C4 | Answer an unmapped access with 0, write nothing, set `fault`, go on | `cpu_fault_test` (`prog/cpu_fault.S`): an unmapped load, and stores of every width, at each of 5 unmapped addresses (`0x0000_4000`, `0x2000_0000`, `0x3FFF_FFFC`, `0x4000_0008`, `0x7FFF_FFFC`), each in its own run that ends in `pass` with `fault` | Fault cause: unmapped read, unmapped write; region x byte enables (unmapped) | Scoreboard; `a_fault_cause`, `a_one_region` |
| C5 | Set `fault` when the core traps | `cpu_fault_test`: an illegal instruction (all zeros), `ebreak`, a misaligned `lw`, `sh` and `sw`, a jump to an address that is 2 mod 4, a jump to an unmapped address (the fetch reads 0); each run ends in a trap | Fault cause: illegal instruction, misaligned access; fetch from an unmapped address | Scoreboard; `a_fault_cause`, `a_fault_sticky` |
| C6 | Come out of reset with every pin low and run again | `cpu_reset_test`: reset while idle (the core stopped by 3 traps); 3 resets during a RAM access and 3 during an external transfer that waits, at random points of `prog/cpu_ext.c` with 5 to 20 waits. `cpu_fault_test`: a clean run after each of the 17 faults. Every run after a reset ends in `pass` with `fault` low | Reset while idle, during a RAM access, during a waiting external transfer | Scoreboard (pins and `bus_valid` low in reset); the responder drops the waiting transfer; `a_reset_quiet` |
| C7 | Run RV32I programs with the core as configured. A smoke test, not ISA verification | `cpu_selfcheck_test` (`prog/cpu_selfcheck.c`): 42 checks of every ALU instruction with registers and with an immediate, `lui`, `auipc`, the six branches taken and not taken, `jal`, `jalr`, every load and store width and sign; ends in `pass` | Fetch or data x region | The program's result (`pass` expected); scoreboard |
| C8 | Reach 100% of the coverage model | `cpu_closure_test`: every sequence above in one simulation | All 5 covergroups | The test fails below 100% |

`cpu_smoke_test` runs a short program that sets `value` and ends in `pass`: the environment works.

## Do the tests fail when they should?

`BUGS` is a parameter of `cpu`, one bit per planted bug (`BUG_*` in `rtl/cpu_pkg.sv`). All are in
the wrapper; the core is never changed. The default, 0, is the cpu as specified. `make mutants`
builds each one and runs two tests on it. Both must catch it with a scoreboard mismatch.

| `BUGS` | Planted problem | Tests | Result |
|---|---|---|---|
| `0000001` | The RAM's byte enables in the wrong order | `cpu_ram_test`, `cpu_selfcheck_test` | Caught by both: 1 mismatch each |
| `0000010` | An external read returns the RAM's read data | `cpu_ext_test`, `cpu_reset_test` | Caught by both: 16 and 247,472 mismatches |
| `0000100` | `bus_valid` only in the first clock of a waiting transfer | `cpu_ext_test`, `cpu_reset_test` | Caught by both: 25 and 120 mismatches, 39 and 176 assertion errors |
| `0001000` | A status write also writes `value` | `cpu_status_test`, `cpu_smoke_test` | Caught by both: 419 and 110 mismatches, 13 and 1 assertion errors |
| `0010000` | An unmapped access does not set `fault` | `cpu_fault_test`, `cpu_ram_test` | Caught by both: 1,434 and 149 mismatches |
| `0100000` | The RAM is decoded from address bits 31:30 only: unmapped addresses below `0x4000_0000` reach the RAM | `cpu_ram_test`, `cpu_fault_test` | Caught by both: 150 and 318 mismatches |
| `1000000` | `fault` does not follow the core's trap | `cpu_fault_test`, `cpu_reset_test` | Caught by both: 11,999,355 and 5,999,689 mismatches |

## Coverage model (`cpu/env/cpu_coverage.sv`)

Sampled by the scoreboard from what the monitors saw. The cause of a trap is named from the
instruction at the core's `pc` (a probe), for coverage only: a misaligned `pc`, or a load, store,
jump or branch there, is a misaligned access; anything else is an illegal instruction.

| Covergroup | Sampled | Bins |
|---|---|---|
| `cg_access` | Every finished transfer | Region (RAM, status, value, external, unmapped) x read, word, half low, half high, byte 0 to 3: 40 |
| `cg_wait` | Every finished external transfer | Clocks waited 0, 1, 2-5, 6-20 x read or write |
| `cg_fetch` | Every finished transfer | Fetch or data x region, without fetches from the status registers: 8 |
| `cg_fault` | Every unmapped access, every trap | Unmapped read, unmapped write, illegal instruction, misaligned access |
| `cg_reset` | Every fall of `rst_n` | The core idle, in a RAM access, in an external transfer that waits |

Single tests stay below 100%: only `cpu_reset_test` resets during transfers, only `cpu_fault_test`
makes every fault. `cpu_closure_test` must reach 100% of all five.

## Assertions (`sva/cpu_sva.sv`)

Bound into `cpu`. A failure is a `uvm_error` with id `CPU_SVA`, so it counts in the summary and the
run goes on.

| Assertion | Checks |
|---|---|
| `a_bus_hold` | A waiting external transfer keeps `bus_valid`, the address, the data and the byte enables until `bus_ready` |
| `a_bus_ext_only` | `bus_valid` only for an address of the external bus |
| `a_bus_every_ext` | Every request of the core for an external address is on the bus |
| `a_one_region` | At most one region acts in a clock: RAM write, status write, value write, bus transfer, unmapped access |
| `a_internal_now` | A request for an internal address is answered in the same clock |
| `a_fault_cause` | `fault` rises only in the clock after an unmapped access or a trap |
| `a_fault_sticky` | `fault` does not fall while `rst_n` is high |
| `a_status_cause` | `done`, `pass`, `fail` change only in the clock after a status write |
| `a_value_cause` | `value` changes only in the clock after a value write |
| `a_reset_quiet` | While `rst_n` is low: no `bus_valid`, no write, every pin low |

The bus responder also checks bus rule 1 itself and counts a break as a check failure.

## Measurements

| Number | Run | Source |
|---|---|---|
| Clocks per instruction, by class, and per external transfer with 3 waits | `make perf` (`cpu_perf_test`, `prog/cpu_perf.S`) | The scoreboard notes every change of `value`; the program changes it before each block of 32 instructions of one class |
| Simulation speed | `make regress` | Clocks checked and the wall time of each test |

## Run it

```bash
make progs                             # the test programs (needs riscv64-unknown-elf-gcc)
make regress                           # every test
make sim TEST=cpu_ext_test SEED=7      # one of them
make mutants                           # 7 planted bugs, one build each
make perf                              # clocks per instruction class
./build/uvm/Vtb_cpu_top +UVM_TESTNAME=cpu_ext_test +WAIT_MIN=0 +WAIT_MAX=40 +COUNT=500
```

Logs go to `build/logs/`. One build takes about 1.5 minutes with `JOBS=2`.

| Knob | Default | Effect |
|---|---:|---|
| `+WAIT_MIN`, `+WAIT_MAX` | set by each test | Clocks the bus responder waits before `bus_ready` |
| `+P_WAIT=p` | set by each test | % of external transfers that wait at all |
| `+COUNT=n` | 100 | Random accesses per run of `prog/cpu_ext.c` |
| `+MAX_CLOCKS=n` | 2,000,000 | A run that has not ended after n clocks is stuck: an error |
| `+PROG_DIR=dir` | `build/prog` | Where the hex files are |
| `SEED=n` | 1 | Every random choice: seeds of the programs, waits, reset points |

`tools/regress.py` reads two of its columns its own way here. `cycles` is the number of clocks
checked with `rst_n` high. `lanes ok` counts the runs of a program that ended as they must
(`pass`, `pass` with `fault`, or a trap).

## Status

| Date | Code | Result |
|---|---|---|
| 2026-12-05 | UVM skeleton: bus responder, both monitors, a scoreboard that counts | `cpu_smoke_test` passed (`make sim`, seed 1): 180 clocks, the run ended in `pass`. No model yet |
| 2026-12-05 | Memory-map model, scoreboard, 8 tests, assertions | 8 of 8 tests passed (`make regress`, seed 1), 0 mismatches, 0 assertion errors, 110 of 110 runs ended as they must. `cpu_closure_test` reached 100% of 5 covergroups. Planted bugs not run yet |
| 2026-12-05 | Planted bugs | 7 of 7 caught by both of their tests (`make mutants`, seed 1), each with scoreboard mismatches. Mismatch counts in the table above. A bug that stops a run's end (`0000010`, `1000000`) runs to `MAX_CLOCKS`: up to 184 s per test |
| 2026-12-05 | Final, from a clean tree | `make regress` seeds 1 and 2: 8 of 8 tests passed each, 0 mismatches, 0 assertion errors, 110 of 110 runs ended as they must, `cpu_closure_test` 100%. `make mutants`: 7 of 7 caught by both tests, the same counts. `make perf` gives the clocks per instruction in `src/components/cpu/README.md` |

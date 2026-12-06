# cpu test plan

**What the cpu must do, which test shows it, and what decides pass or fail.** All testing is UVM.
The specification is [../README.md](../README.md).

The tests verify this repository's wrapper: the RAM, the address decode, the status registers,
the external bus, the input stream and the faults. The core, PicoRV32, is verified upstream and is not verified
again here. There is no model of the instruction set. One test runs a program that checks the
core's own results, as a smoke test of the core as configured, not as verification of RV32I.

## How correctness is decided

| Level | What runs | The cpu's behaviour is compared with | Why that is trusted |
|---|---|---|---|
| Wrapper (`src/components/cpu/`) | Test programs on the core; the external bus answered by a responder with waits; the input stream fed by an agent with gaps; resets | A model of the memory map. It sees every request the core makes on its memory interface (a probe inside `cpu`) and predicts, clock by clock, what the wrapper must do with it | The model is written from the specification's memory map and transfer rules, and knows nothing of the wrapper's RTL. Its RAM starts from the same hex file as the cpu's RAM |
| Core | `cpu_selfcheck_test`: a program that computes known results and ends in `pass` or `fail` | The program's own expected values | A smoke test of the core as configured. The core is verified upstream with riscv-formal |

![The UVM environment](../docs/img/tb.svg)

| Class | Job |
|---|---|
| Program | C or assembly in `prog/`, built with `riscv64-unknown-elf-gcc` and the cpu's `sw/` (start code, linker script, `cpu.h`) into a hex file under `build/`. The testbench loads it into the cpu's RAM through the hierarchy, in reset |
| Bus responder | Plays the external bus. A memory of its own; answers each transfer after 0 to N clocks (knobs). A sequence may preset its words: the programs read their knobs from it |
| Stream agent | A UVM agent on the input stream: sequencer, driver and monitor; passive (`is_active` = `UVM_PASSIVE`), the monitor only. `cpu_stream_seq` sends `cpu_stream_item`s (a word and its gap) from a list of words, with a gap of 0 to N clocks before each (knobs; 0 is back to back). The driver leaves the gap, then holds the word until it is taken. A reset takes nothing and the word stays offered. A new stream, started in reset, first drops the words not yet taken: the sequence stops sending and the driver ends its item untaken (the reset pattern of `hostlink_bus_driver`, no process killed). The monitor is passive: every clock, `in_valid`, `in_ready`, `in_data`, whether a word is taken and whether the take is back to back. The agent's analysis port carries its reports |
| Core monitor | Passive. Every clock: the core's request (`mem_valid`, address, data, byte enables, fetch or data), the answer the wrapper gave (`mem_ready`, read data) and the core's `trap`. Probes inside `cpu` |
| Pin monitor | Passive. Every clock: the external bus and the status pins |
| Stream program | `prog/cpu_stream.c`: reads a length word, then that many words, by waiting on `IN_DATA`, by polling `IN_STATUS` first, or by byte and half-word loads; stores each word it read to the external bus. The scoreboard compares those words with the ones the sequence sent, so the testbench sees both ends |
| Model and scoreboard | Predicts and compares, below |
| Coverage | Sampled from what the monitors saw |

The scoreboard pairs the two monitors' reports of each clock. For the request seen in that clock
the model predicts:

1. **The answer.** RAM, status, value, `IN_STATUS`, unmapped, a write to `IN_DATA`: `ready` in
   the same clock. External: `ready` equal to `bus_ready`. A read of `IN_DATA`: `ready` equal to
   `in_valid`.
2. **The read data, when `ready`.** RAM: the model's word. Status and value: the model's
   registers. External: `bus_rdata` of that clock. `IN_DATA`: `in_data` of that clock.
   `IN_STATUS`: `in_valid` of that clock in bit 0. Unmapped: 0.
3. **The bus.** External request: `bus_valid` high with the core's address, data and byte
   enables, every clock until `ready`. Any other request, or none: `bus_valid` low.
4. **The stream.** A read of `IN_DATA`: `in_ready` high, every clock until `ready`. Any other
   request, or none, or `rst_n` low: `in_ready` low. So a word is taken exactly in the clock a
   read of `IN_DATA` ends.
5. **The state after the clock.** A RAM write updates the model's RAM with the byte enables.
   A status or value write updates the model's registers. An unmapped access or the core's
   `trap` sets the model's `fault`. The pins in the next clock must equal the model's registers.

A difference in any of these is a mismatch. `rst_n` low resets the model's registers, not its RAM,
and drops a request in progress. So every RAM write, every read, every bus transfer, every take
from the stream and every change of a pin is checked in the clock it happens.

At the end of a run of `prog/cpu_stream.c` the scoreboard also checks both ends of the stream. The
words taken, as the stream monitor saw them (never the driver's own record), must be exactly the
length word and the words after it that the sequence sent, in order. The words the program stored
on the external bus must be those words (or, for a byte or half-word load, those bytes). A
difference is a mismatch.

## Requirements

| # | The cpu must | Test | Coverage | Checked by |
|---|---|---|---|---|
| C1 | Read and write the RAM with byte enables, over the whole RAM, with no wait | `cpu_ram_test` (`prog/cpu_ram.S`): from the end of the program to the last word, words (`sw`, `lw`), then each word as two halves (`sh`; `lw`, `lh`, `lhu`), then as four bytes (`sb`; `lw`, `lb`, `lbu`); every word of the RAM read, program included; the word after the RAM | Region x read or write x byte enables (RAM) | Scoreboard (every access); the program's own compare; `a_internal_now` |
| C2 | Make exactly one bus transfer per external request, held until `bus_ready` | `cpu_ext_test` (`prog/cpu_ext.c`): 100 random words, halves and bytes at random addresses from `0x8001_0000` up, each stored and loaded back signed and unsigned; four stores then four loads back to back; a function copied to the bus and run there. Four runs: 0 waits, 1 wait, 0 to 20 waits (one transfer in four without a wait), 6 to 20 waits | Region x read or write x byte enables (external); waits 0, 1, 2-5, 6-20 x read or write; fetch from the bus | Scoreboard; the responder's bus rule check; `a_bus_hold`, `a_bus_ext_only`, `a_bus_every_ext` |
| C3 | Set the status pins and `value` from the program, read them back | `cpu_status_test` (`prog/cpu_status.c`): all 8 status patterns; status by half and byte, and stores to its bytes 1 to 3 that must change nothing; `value` by word, halves and bytes, read back at every width; `value` all ones, then all zeros, so every bit rises and falls | Region x read or write x byte enables (status, value) | Scoreboard (pins every clock); `a_status_cause`, `a_value_cause` |
| C4 | Answer an unmapped access with 0, write nothing, set `fault`, go on | `cpu_fault_test` (`prog/cpu_fault.S`): an unmapped load, and stores of every width, at each of 5 unmapped addresses (`0x0000_4000`, `0x2000_0000`, `0x3FFF_FFFC`, `0x4000_0010`, `0x7FFF_FFFC`), each in its own run that ends in `pass` with `fault` | Fault cause: unmapped read, unmapped write; region x byte enables (unmapped) | Scoreboard; `a_fault_cause`, `a_one_region` |
| C5 | Set `fault` when the core traps | `cpu_fault_test`: an illegal instruction (all zeros), `ebreak`, a misaligned `lw`, `sh` and `sw`, a jump to an address that is 2 mod 4, a jump to an unmapped address (the fetch reads 0); each run ends in a trap | Fault cause: illegal instruction, misaligned access; fetch from an unmapped address | Scoreboard; `a_fault_cause`, `a_fault_sticky` |
| C6 | Come out of reset with every pin low and run again | `cpu_reset_test`: reset while idle (the core stopped by 3 traps); 3 resets during a RAM access and 3 during an external transfer that waits, at random points of `prog/cpu_ext.c` with 5 to 20 waits. `cpu_fault_test`: a clean run after each of the 17 faults. Every run after a reset ends in `pass` with `fault` low | Reset while idle, during a RAM access, during a waiting external transfer | Scoreboard (pins and `bus_valid` low in reset); the responder drops the waiting transfer; `a_reset_quiet` |
| C7 | Run RV32I programs with the core as configured. A smoke test, not ISA verification | `cpu_selfcheck_test` (`prog/cpu_selfcheck.c`): 42 checks of every ALU instruction with registers and with an immediate, `lui`, `auipc`, the six branches taken and not taken, `jal`, `jalr`, every load and store width and sign; ends in `pass` | Fetch or data x region | The program's result (`pass` expected); scoreboard |
| C8 | Reach 100% of the coverage model | `cpu_closure_test`: every sequence of this table in one simulation | All 7 covergroups | The test fails below 100% |
| C9 | Take one word of the stream per read of `IN_DATA`, in order, bit for bit, waiting as long as no word is offered; show `in_valid` in `IN_STATUS`; ignore writes to both | `cpu_stream_test` (`prog/cpu_stream.c`): stores of every width to `IN_DATA` and `IN_STATUS`, then 64 words per run. Five runs: waiting reads with the words back to back; waiting reads with gaps of 0 to 60 clocks (one word in four without a gap); polling `IN_STATUS` with gaps of 0 to 60; mixed waiting, polling, byte and half-word loads with gaps of 0 to 3; waiting reads with gaps of 50 to 120. The program's loop takes about 45 clocks per word, so only gaps longer than that make a read wait | Region x read or write x byte enables (`IN_DATA`, `IN_STATUS`); wait 0, 1, many; back to back or after a gap; poll seen empty, seen full | Scoreboard (every clock); both ends of the stream; `a_in_ready_read`, `a_in_one_take` |
| C10 | Drop a waiting read of `IN_DATA` in reset and take nothing; run again after reset | `cpu_stream_reset_test`: 3 resets while a read of `IN_DATA` waits (gaps of 60 to 120), 3 resets between words (in a RAM access, after 1 to 30 words), the stream offered while `rst_n` is low; each followed by a full run that ends in `pass` | Reset during a wait on `IN_DATA` | Scoreboard (`in_ready` low in reset); both ends of the stream; `a_in_reset` |
| C11 | Mix the stream with external-bus traffic | `cpu_stream_ext_test`: `prog/cpu_stream.c` storing each word on the bus and loading it back, with bus waits of 0 to 20 and stream gaps of 0 to 60; then mixed loads with 1 wait and back-to-back words | The stream's coverage with external waits | Scoreboard; both ends; the program's own compare; the bus assertions |
| C12 | Run the program the RAM holds from `RAM_INIT`, as the top level builds it | `cpu_init_test`: `tb_cpu_top` built with `RAM_INIT` = `build/prog/cpu_smoke.hex` (the second build of `make coverage`); nothing loaded through the hierarchy; `cpu_smoke` must end in `pass` | | Scoreboard (every fetch against a model loaded from the same file) |

`cpu_smoke_test` runs a short program that sets `value` and ends in `pass`: the environment works.

## Do the tests fail when they should?

`BUGS` is a parameter of `cpu`, one bit per planted bug (`BUG_*` in `rtl/cpu_pkg.sv`). All are in
the wrapper; the core is never changed. The default, 0, is the cpu as specified. `make mutants`
builds each one and runs two tests on it. Both must catch it with a scoreboard mismatch. On seeds
1 to 8 (`make mutants SEED=1,2,3,4,5,6,7,8`, 2026-12-06) each of the 9 was caught by both of its
tests on all 8 seeds, 144 runs.

| `BUGS` | Planted problem | Tests | Result |
|---|---|---|---|
| `000000001` | The RAM's byte enables in the wrong order | `cpu_ram_test`, `cpu_selfcheck_test` | Caught by both: 1 mismatch each |
| `000000010` | An external read returns the RAM's read data | `cpu_ext_test`, `cpu_reset_test` | Caught by both: 16 and 247,472 mismatches |
| `000000100` | `bus_valid` only in the first clock of a waiting transfer | `cpu_ext_test`, `cpu_reset_test` | Caught by both: 25 and 120 mismatches, 39 and 176 assertion errors |
| `000001000` | A status write also writes `value` | `cpu_status_test`, `cpu_smoke_test` | Caught by both: 419 and 110 mismatches, 13 and 1 assertion errors |
| `000010000` | An unmapped access does not set `fault` | `cpu_fault_test`, `cpu_ram_test` | Caught by both: 1,434 and 149 mismatches |
| `000100000` | The RAM is decoded from address bits 31:30 only: unmapped addresses below `0x4000_0000` reach the RAM | `cpu_ram_test`, `cpu_fault_test` | Caught by both: 150 and 318 mismatches |
| `001000000` | `fault` does not follow the core's trap | `cpu_fault_test`, `cpu_reset_test` | Caught by both: 11,999,355 and 5,999,689 mismatches |
| `010000000` | A read of `IN_DATA` does not wait for `in_valid`: it ends at once with whatever is on `in_data` | `cpu_stream_test`, `cpu_stream_reset_test` | Caught by both: 51 and 136 mismatches, 47 and 132 assertion errors |
| `100000000` | The take lasts one clock too long: `in_ready` stays high in the clock after a read of `IN_DATA` ends, so a word offered back to back is taken and lost | `cpu_stream_test`, `cpu_stream_ext_test` | Caught by both: 257 and 135 mismatches, 325 and 195 assertion errors |

## Coverage model (`cpu/env/cpu_coverage.sv`)

Sampled by the scoreboard from what the monitors saw. The cause of a trap is named from the
instruction at the core's `pc` (a probe), for coverage only: a misaligned `pc`, or a load, store,
jump or branch there, is a misaligned access; anything else is an illegal instruction.

| Covergroup | Sampled | Bins |
|---|---|---|
| `cg_access` | Every finished transfer | Region (RAM, status, value, `IN_DATA`, `IN_STATUS`, external, unmapped) x read, word, half low, half high, byte 0 to 3: 56 |
| `cg_wait` | Every finished external transfer | Clocks waited 0, 1, 2-5, 6-20 x read or write |
| `cg_fetch` | Every finished transfer | Fetch or data x region, without fetches from the status registers and the stream's registers: 10 |
| `cg_fault` | Every unmapped access, every trap | Unmapped read, unmapped write, illegal instruction, misaligned access |
| `cg_reset` | Every fall of `rst_n` | The core idle, in a RAM access, in an external transfer that waits, in a read of `IN_DATA` that waits |
| `cg_stream` | Every take (a read of `IN_DATA` that ends) | Clocks the read waited: 0, 1, many (2 or more); the take back to back (`in_valid` high in every clock since the take before) or after a gap |
| `cg_poll` | Every read of `IN_STATUS` | Seen empty (bit 0 = 0), seen full (bit 0 = 1) |

Single tests stay below 100%: only `cpu_reset_test` resets during transfers, only `cpu_fault_test`
makes every fault, only the stream tests use the stream. `cpu_closure_test` must reach 100% of all
seven.

## Assertions (`sva/cpu_sva.sv`)

Bound into `cpu`. A failure is a `uvm_error` with id `CPU_SVA`, so it counts in the summary and the
run goes on.

| Assertion | Checks |
|---|---|
| `a_bus_hold` | A waiting external transfer keeps `bus_valid`, the address, the data and the byte enables until `bus_ready` |
| `a_bus_ext_only` | `bus_valid` only for an address of the external bus |
| `a_bus_every_ext` | Every request of the core for an external address is on the bus |
| `a_one_region` | At most one region acts in a clock: RAM write, status write, value write, bus transfer, unmapped access |
| `a_internal_now` | A request for an internal address is answered in the same clock, but a read of `IN_DATA`, which waits for `in_valid` |
| `a_fault_cause` | `fault` rises only in the clock after an unmapped access or a trap |
| `a_fault_sticky` | `fault` does not fall while `rst_n` is high |
| `a_status_cause` | `done`, `pass`, `fail` change only in the clock after a status write |
| `a_value_cause` | `value` changes only in the clock after a value write |
| `a_reset_quiet` | While `rst_n` is low: no `bus_valid`, no write, every pin low |
| `a_in_ready_read` | `in_ready` is high exactly while the core asks for a read of `IN_DATA` |
| `a_in_one_take` | A take (`in_valid` and `in_ready`) ends the read in its clock, and a read of `IN_DATA` ends only with a take: one take per read |
| `a_in_reset` | While `rst_n` is low: `in_ready` low, so nothing is taken |

The bus responder also checks bus rule 1 itself and counts a break as a check failure.

## Measurements

| Number | Run | Source |
|---|---|---|
| Clocks per instruction, by class, per external transfer with 3 waits, and per read of `IN_DATA` with the words back to back and with a gap of 8 clocks after each take | `make perf` (`cpu_perf_test`, `prog/cpu_perf.S`) | The scoreboard notes every change of `value`; the program changes it before each block of 32 instructions of one class |
| Simulation speed | `make regress` | Clocks checked and the wall time of each test |

## Code coverage

What the covergroups cannot show: which RTL lines and which signal bits the tests never exercise.
`make coverage` builds the testbench twice more with Verilator's `--coverage-line
--coverage-toggle` in `build/cov/` (the normal build stays without it, since coverage slows the
simulation): once as `make regress` builds it, and once with `RAM_INIT` =
`build/prog/cpu_smoke.hex`, as the top level builds the cpu. It runs every test of `make regress`
(11) on the first and `cpu_init_test` on the second, once on `SEED`, and merges the 12 data files
with [`tools/coverage.py`](../../../../tools/coverage.py). A line point is one block of
statements. A toggle point is one bit in one direction, so a bit has two. In these builds coverage
is off for the testbench and UVM files: with a line counter inside `vif()`, Verilator 5.055
rejects `@(posedge vif().clk)` ("Impure function calls in sensitivity lists"). The RTL keeps it.
The PicoRV32 core is third-party code: its row is shown apart, is not in the total, and its holes
are not listed.

Every point of the component's own files is hit by a test or listed with its reason in
[`coverage_exclude.txt`](coverage_exclude.txt). `make coverage` runs `tools/coverage.py --strict`:
it fails on a point neither hit nor excluded, on an exclusion that excludes nothing and on one
that matches a hit point.

Measured 2026-12-06 from a clean tree (`git clean -xfdq`), `JOBS=2`: `SEED=1` 345 s with both
builds, `build/cov/` 1.4 GB. The same numbers on seeds 2, 3 and 4 (71 s to 74 s each, builds
reused).

| RTL file | Line hit | Line excluded | Line total | Toggle hit | Toggle excluded | Toggle total |
|---|---:|---:|---:|---:|---:|---:|
| `cpu_pkg.sv` | 0 | 0 | 0 | 0 | 0 | 0 |
| `cpu_ram.sv` | 10 | 0 | 10 | 188 | 0 | 188 |
| `cpu_map.sv` | 18 | 2 | 20 | 752 | 70 | 822 |
| `cpu_regs.sv` | 10 | 0 | 10 | 166 | 58 | 224 |
| `cpu.sv` | 0 | 0 | 0 | 1,016 | 274 | 1,290 |
| Total | 38 | 2 | 40 | 2,122 | 402 | 2,524 |
| `vendor/picorv32/picorv32.v`: vendored, not ours, no target | 314 | - | 524 | 3,140 | - | 4,944 |

| Exclusion reason | Points | What |
|---|---:|---|
| Constant by construction | 2 line | The `if` of planted bugs `BUG_RAM_ALIAS` and `BUG_BYTE_ORDER` in `cpu_map.sv` |
| Constant by construction | 204 toggle | Core outputs of features `cpu.sv` switches off: `pcpi_valid`, `pcpi_insn` (no PCPI, MUL, DIV), `eoi` (no IRQ), `trace_valid`, `trace_data` (no trace) |
| Constant by construction | 24 toggle | Address bits 1:0 of `core_addr`, `core_la_addr`, `bus_addr`: the core's addresses are word aligned |
| Constant by construction | 174 toggle | `regs_status` bits 31:3, tied to 0 |

## Run it

```bash
make progs                             # the test programs (needs riscv64-unknown-elf-gcc)
make regress                           # every test
make sim TEST=cpu_ext_test SEED=7      # one of them
make mutants                           # 9 planted bugs, one build each
make perf                              # clocks per instruction class
make coverage                          # line and toggle coverage of the RTL
./build/uvm/Vtb_cpu_top +UVM_TESTNAME=cpu_ext_test +WAIT_MIN=0 +WAIT_MAX=40 +COUNT=500
```

Logs go to `build/logs/`. One build takes about 2 minutes with `JOBS=2` (1 min 52 s on 2026-12-06).

| Knob | Default | Effect |
|---|---:|---|
| `+WAIT_MIN`, `+WAIT_MAX` | set by each test | Clocks the bus responder waits before `bus_ready` |
| `+P_WAIT=p` | set by each test | % of external transfers that wait at all |
| `+GAP_MIN`, `+GAP_MAX` | set by each test | Clocks of `in_valid` low that `cpu_stream_seq` gives each word |
| `+P_GAP=p` | set by each test | % of words with a gap at all |
| `+COUNT=n` | 100 | Random accesses per run of `prog/cpu_ext.c`; words per run of `prog/cpu_stream.c` (64 if not given) |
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
| 2026-12-06 | Input stream: stream agent, model of `IN_DATA` and `IN_STATUS`, 3 tests, 3 assertions, 2 covergroups, 2 planted bugs | 11 of 11 tests passed (`make regress`, seed 1), 0 mismatches, 0 assertion errors, 69 of 69 runs ended as they must, `cpu_closure_test` 100% of 7 covergroups. `make mutants` (seed 1): 9 of 9 caught by both tests, counts in the table above. `cpu_stream_reset_test` on `010000000` runs 3 times to `MAX_CLOCKS` (no read ever waits, so the reset point is never found): 91 s |
| 2026-12-06 | Final, from a clean tree (`git clean -xfdq`) | `make check` at the root: 13 of 13 steps passed. `make regress` seeds 1 and 2: 11 of 11 tests passed each, 0 mismatches, 0 assertion errors, 69 of 69 runs ended as they must, `cpu_closure_test` 100%. `make mutants`: 9 of 9 caught by both tests, the same counts. `make synth`, `make fmax`, `make perf` gave the numbers in `src/components/cpu/README.md` |
| 2026-12-06 | The stream agent as a standard UVM agent (item, sequencer, driver, sequence; words taken from the monitor), from a clean tree | `make regress` seeds 1 and 2: 11 of 11 tests passed each, 0 mismatches, 0 assertion errors, 69 of 69 runs ended as they must, `cpu_closure_test` 100%. `make mutants`: 9 of 9 caught by both tests. The seven older bugs gave the same counts; the two stream bugs the counts in the table above |
| 2026-12-06 | Code coverage closed: `cpu_status.c` writes `value` all ones and all zeros, `cpu_init_test` on a `RAM_INIT` build, `coverage_exclude.txt`, `make coverage` strict | `make coverage` from a clean tree, `JOBS=2`, seeds 1, 2, 3, 4 each by itself: passed, every point hit or excluded (table above). `make regress SEED=1,2,3,4`: 44 of 44 runs passed (11 tests). `make mutants SEED=1`: 9 of 9 bugs caught, 18 of 18 runs |

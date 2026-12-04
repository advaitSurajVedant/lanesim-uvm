# tile test plan

All testing is UVM. Results are from the last full run; `make` targets reproduce each one.

## How correctness is decided

```mermaid
flowchart LR
  subgraph isa["Instruction level (uvm/isa)"]
    P["random + directed<br/>programs"] --> T0["v0"]
    P --> T1["v1 or v2"]
    T0 --> S1["scoreboard"]
    T1 --> S1
    M["instruction-set<br/>model"] --> S1
  end
  subgraph des["Design level (uvm/design)"]
    D["a design from<br/>uvm/designs"] --> C["compiler"] --> TL["tile"]
    D --> RTL["64 copies of the RTL<br/>simulated by Verilator"]
    TL --> S2["scoreboard"]
    RTL --> S2
  end
```

| Level | The tile's answer is compared with | Why it is trusted |
|---|---|---|
| Instruction | v0, and a model of the instruction set | v0 is one stage; the model is a few lines per instruction |
| Design | The same design's Verilog, simulated directly by Verilator, one copy per lane | Verilator is an independent simulator; it never sees the tile or the compiler |

Assertions (`uvm/sva/`) are bound into every tile and run in every test.

## Requirements

| # | The tile must | Test | Coverage | Checked by | Status |
|---|---|---|---|---|---|
| T1 | Execute `LUT`, `NOP`, `EDGE` correctly | `isa_smoke_test`, `isa_random_test` | Opcode, source kind, destination kind, table kind | Model, v0 | Pass |
| T2 | Give a reader the newest value when a write is 1 to 5 slots ahead | `isa_bypass_test`, `isa_hazard_test` | Distance x source slot (24 bins); two writes in flight | Model, v0, assertions | Pass |
| T3 | Run programs shorter than the pipeline | `isa_short_test` | Run length 1, 2-5, 6-40, 41+ | Model, v0 | Pass |
| T4 | Swap every flip-flop at `EDGE`, across many cycles | `isa_ff_test` | Bank at start x run length | Model, v0 | Pass |
| T5 | Let the host write and read every row on both banks | `isa_host_test` | Row address range | Model, v0, host-port assertions | Pass |
| T6 | Raise `error` on an unknown opcode or a program with no `EDGE` | `isa_error_test` | Error flag; ran off the end | Model, v0 | Pass |
| T7 | Reach 100% of the coverage model | `isa_closure_test` | All three covergroups | Fails below 100% | Pass |
| T8 | Run a compiled design exactly as its RTL does, in 64 lanes | `acc_smoke`, `acc_random`, `acc_mixed`, `acc_corner`, `acc_reset` | Accumulator states and events | Verilator reference, design assertions | Pass |
| T9 | Keep v2's bank rule | `isa_error_test` on v2, `make fuzz-banks` | n/a | v2 assertions; 300 random netlists | Pass |

## Do the tests fail when they should?

| Planted problem | Run | Expected | Result |
|---|---|---|---|
| v1 with one bypass path off (3 cases), all off | `make mutants` | Mismatches in bypass and hazard tests | 4 of 4 caught |
| v2 with one forwarding path off (5 cases), all off | `make mutants-v2` | Mismatches | 6 of 6 caught |
| A wrong design (reset only works when enabled) | `make bug-demo` | Design checks fire, tile still matches RTL | Caught |
| One flipped bit in the program | `make fault-demo` | Scoreboard mismatches | Caught |

## Measurements

| Number | Run | Source |
|---|---|---|
| Clocks per simulated cycle, run + host I/O | `make perf` | Counted by the UVM driver in every design-level test |
| LUTs, flip-flops, block RAM | `make synth` | Yosys. Not available from simulation |
| Longest path in gates | `make depth` | Yosys netlist. Not available from simulation |

More detail: [docs/verification.md](docs/verification.md), [docs/testbench.md](docs/testbench.md).

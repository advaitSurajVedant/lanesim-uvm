# tile: the LaneSim processor

**Runs a compiled design on 64 tests per clock. Three versions, each checked against the one before.**

```mermaid
flowchart LR
  P["program<br/>from ../compiler/"] --> T
  subgraph T["tile"]
    direction TB
    PM["program memory<br/>4-input LUT instructions"] --> EX["execute<br/>1 instruction = 64 tests"]
    EX <--> SM["state memory<br/>rows of 64 bits"]
  end
  H["host port"] <-- "write inputs · run · read outputs" --> T
```

## Three versions

All three run the same instructions. v1 and v2 must match v0 on every row of every run.

```mermaid
flowchart LR
  v0["<b>v0</b><br/>1 stage<br/>simple enough to<br/>trust by reading"] -->|"add a pipeline<br/>around block RAM"| v1["<b>v1</b><br/>6 stages<br/>bypass network"]
  v1 -->|"split memory into banks,<br/>shorten the longest path"| v2["<b>v2</b><br/>10 stages<br/>4 banks"]
```

| | v0 | v1 | v2 |
|---|---:|---:|---:|
| Pipeline stages | 1 | 6 | 10 |
| State memory | LUT RAM | 4 copies, 256 Kbit | 4 banks, 64 Kbit |
| Longest path (gates) | not measured | 13 | 6 |
| LUTs (Yosys `synth_xilinx`) | 3,400 | 1,536 | 2,047 |
| Clocks per simulated cycle, accumulator | 37 + 24 host | 42 + 24 host | 48 + 24 host |

![v2 pipeline](docs/img/v2_pipeline.svg)

Why each version exists: reviews for [v0](docs/reviews/001-v0-single-cycle-tile/README.md),
[v1](docs/reviews/002-v1-pipeline/README.md), [v2](docs/reviews/003-v2-banked-pipeline/README.md).
The estimated clock gain of v2 over v1 is in [docs/speedup.md](docs/speedup.md).

## How it is verified

Five layers. Each one catches what the layer before cannot.

```mermaid
flowchart TB
  A["<b>1. Lockstep</b> (bench)<br/>v1 or v2 beside v0, every row compared"] --> B
  B["<b>2. Instruction-level UVM</b><br/>random programs against a model, coverage to 100%"] --> C
  C["<b>3. Design-level UVM</b><br/>a real design on the tile against 64 copies of its RTL"] --> D
  D["<b>4. Assertions</b><br/>pipeline timing and host-port rules, always on"] --> E
  E["<b>5. Planted bugs</b><br/>switch off each bypass path; the tests must fail"]
```

| Layer | Run it | Result |
|---|---|---|
| Lockstep | `make lockstep`, `make lockstep-v2` | v1: ~4.9 million row reads, 0 mismatches. v2: ~5.9 million, 0 |
| Instruction-level UVM | `make isa-regress`, `make isa-regress-v2` | 9 of 9 tests, coverage 100% |
| Design-level UVM | `make regress TILE=v0`, `v1` or `v2` | 5 of 5 tests, 0 mismatches |
| Planted bugs | `make mutant-lockstep`, `make mutant-lockstep-v2` | v1: 4 of 4 caught. v2: 6 of 6 |

### The UVM testbench

```mermaid
flowchart LR
  seq["sequences<br/>random + directed programs"] --> a0["agent → v0"]
  seq --> a1["agent → v1 or v2"]
  a0 --> sb["scoreboard<br/>instruction-set model per tile"]
  a1 --> sb
  a1 --> cov["coverage<br/>hazards, instruction mix"]
```

Two testbenches, same shape: `uvm/isa/` (instruction level) and `uvm/design/` (design level).
Each has `agent/ env/ seq/ tests/`, one class per file. Assertions are in `uvm/sva/`.

## Folders

| Folder | Holds |
|---|---|
| `rtl/` | The three tiles, the instruction-format package, the block RAM |
| `uvm/` | Both UVM testbenches and the assertions |
| `bench/` | Lockstep and smoke testbenches, example designs, regression, planted-bug, synthesis and depth scripts |
| `docs/` | [Instruction set](docs/isa.md), [verification plan](docs/verification.md), [testbench](docs/testbench.md), [workflow](docs/workflow.md), reviews |

## Run it

```bash
bench/setup_tools.sh   # once
make lockstep          # seconds
make isa-regress       # UVM; first build takes a few minutes
make regress TILE=v2   # a real design, 64 lanes
make help              # every target
```

<details>
<summary>Sample output</summary>

```
$ make isa-regress
test               cycles lanes ok mismatch checks   SVA    cov   time  result
isa_smoke_test          3    64/64        0      0     0  54.2%   0.0s  PASS
isa_bypass_test       117    64/64        0      0     0  78.9%   0.3s  PASS
isa_short_test         25    64/64        0      0     0  63.0%   0.1s  PASS
isa_random_test       240    64/64        0      0     0  89.0%   5.7s  PASS
isa_hazard_test       240    64/64        0      0     0  89.0%   5.9s  PASS
isa_ff_test           372    64/64        0      0     0  86.0%   8.4s  PASS
isa_host_test           2    64/64        0      0     0  27.4%   0.1s  PASS
isa_error_test          3    64/64        0      0     0  84.9%   0.1s  PASS
isa_closure_test      630    64/64        0      0     0 100.0%  13.3s  PASS

$ make mutant-lockstep
bypass mask 110: CAUGHT (20 mismatches shown, 184 assertion failures)
bypass mask 101: CAUGHT (20 mismatches shown, 228 assertion failures)
bypass mask 011: CAUGHT (20 mismatches shown, 256 assertion failures)
bypass mask 000: CAUGHT (20 mismatches shown, 668 assertion failures)
```

Single tests stay below 100% coverage by design. `isa_closure_test` runs every sequence in one
simulation and fails unless all three covergroups reach 100%.
</details>

<details>
<summary>The v1 pipeline, clock by clock</summary>

![v1 pipeline](docs/img/v1_pipeline.svg)

![v1 timing](docs/img/v1_timing.svg)

A result reaches the RAM 4 slots after its instruction issues. Readers 1, 2 or 3 slots later get
it from the bypass, so the compiler never inserts NOPs.
</details>

## Not done yet

- **No clock frequency.** v1 and v2 are synthesized but not placed and routed. v2 needs a clock
  1.14x v1's to win on the accumulator.
- **Host I/O costs 24 clocks per simulated cycle.** That is what [`hostlink/`](../hostlink/) is for.

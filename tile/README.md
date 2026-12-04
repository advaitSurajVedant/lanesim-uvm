# tile

**The LaneSim processor. It runs a compiled design on 64 tests per instruction.**

This page is the spec. What is tested, and how, is in [TESTPLAN.md](TESTPLAN.md).

## What it does

```mermaid
flowchart LR
  subgraph tile["tile"]
    direction LR
    PM["program memory<br/>1,024 x 75 bits"] --> F["fetch +<br/>decode"]
    F --> R["read 4 rows"]
    SM[("state memory<br/>1,024 rows x 64 bits")] --> R
    R --> X["truth table<br/>on 64 lanes"]
    X --> W["write 1 row"]
    W --> SM
  end
  H["host port"] -- "program · input rows · start" --> tile
  tile -- "done · output rows · error" --> H
```

Once per simulated clock cycle the host writes the input rows, pulses `start`, waits for `done`,
and reads the output rows. The tile runs the whole program in between.

## Instructions

One instruction is 75 bits.

| Field | Bits | Meaning |
|---|---:|---|
| `op` | 4 | `NOP`, `LUT` or `EDGE` |
| `tt` | 16 | Truth table of the LUT |
| `src3..src0` | 4 x 11 | Rows the LUT reads |
| `dst` | 11 | Row the LUT writes |

| `op` | What it does |
|---|---|
| `LUT` | `row[dst] = tt[{src3, src2, src1, src0}]`, separately in each of the 64 lanes |
| `EDGE` | The design's clock edge: every flip-flop takes its next value, the tile stops and pulses `done` |
| `NOP` | Nothing |

**Flip-flops** have two rows, current and next. `EDGE` flips one bit (`bank`) that swaps the
meaning of every pair, so no data is copied. Details: [docs/isa.md](docs/isa.md).

## Host port

| Signal | Direction | Meaning |
|---|---|---|
| `prog_we`, `prog_addr`, `prog_wdata` | in | Load one instruction |
| `row_we`, `row_addr`, `row_wdata` | in | Write one row |
| `row_re`, `row_rdata`, `row_rvalid` | in, out, out | Read one row. Data arrives 2 clocks later |
| `start` | in | Run the program from address 0 |
| `busy`, `done` | out | Running; one-clock pulse at `EDGE` |
| `error` | out | Unknown opcode, or the program ran off the end |
| `cfg_ff_base` | in | First flip-flop row, from the compiler |

The host may only write or read while the tile is idle.

## Versions

All three run the same instructions and must give the same rows as v0.

```mermaid
flowchart LR
  v0["<b>v0</b><br/>1 stage"] -->|"pipeline around<br/>block RAM"| v1["<b>v1</b><br/>6 stages<br/>bypass"]
  v1 -->|"4 memory banks,<br/>shorter paths"| v2["<b>v2</b><br/>10 stages<br/>forwarding"]
```

| | v0 | v1 | v2 |
|---|---:|---:|---:|
| Pipeline stages | 1 | 6 | 10 |
| State memory | LUT RAM | 4 copies, 256 Kbit | 4 banks, 64 Kbit |
| Longest path (gates) | not measured | 13 | 6 |
| LUTs (Yosys `synth_xilinx`) | 3,400 | 1,536 | 2,047 |
| Clocks per simulated cycle, accumulator (run + host) | 37 + 24 | 42 + 24 | 48 + 24 |

**The pipeline problem.** In v1 a result reaches memory 4 instructions after it starts. An
instruction 1, 2 or 3 slots later that reads the same row would see the old value. The bypass
hands it the new one. v2 has the same problem over 5 slots and solves it with forwarding in 3 stages.

![v2 pipeline](docs/img/v2_pipeline.svg)

<details>
<summary>v1 pipeline and timing</summary>

![v1 pipeline](docs/img/v1_pipeline.svg)

![v1 timing](docs/img/v1_timing.svg)
</details>

Why each version exists: reviews for [v0](docs/reviews/001-v0-single-cycle-tile/README.md),
[v1](docs/reviews/002-v1-pipeline/README.md), [v2](docs/reviews/003-v2-banked-pipeline/README.md).

## Run the tests

```bash
scripts/setup_tools.sh   # once
make isa-regress         # instruction-level UVM on v1  (isa-regress-v2 for v2)
make regress TILE=v2     # a design on the tile against its RTL  (TILE=v0, v1, v2)
make mutants             # planted bugs in v1  (mutants-v2 for v2)
make perf                # clocks per simulated cycle on v0, v1, v2
make help                # every target
```

The first UVM build takes a few minutes.

## Not done yet

- **No clock frequency.** v1 and v2 are synthesized but not placed and routed. v2 needs a clock
  1.14x v1's to win on the accumulator.
- **Host I/O costs 24 clocks per simulated cycle.** The host link is being built to cut that.

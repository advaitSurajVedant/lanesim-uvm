# LaneSim

**A small processor that runs 64 tests of a hardware design at the same time.**

A normal simulator runs one test, then the next. LaneSim turns the design into a program,
and every instruction in that program works on 64 tests in one clock.

## The idea

```mermaid
flowchart LR
  subgraph row["one memory row = one signal of the design"]
    direction LR
    b0["test 0"] --- b1["test 1"] --- b2["test 2"] --- d["..."] --- b63["test 63"]
  end
  i["one instruction<br/>(a 4-input lookup table)"] ==>|"1 clock"| row
```

Each bit of a 64-bit row belongs to a different test. One instruction updates the whole row.

## The system

```mermaid
flowchart LR
  V["Your Verilog<br/>design"] --> C
  subgraph repo["this repository"]
    C["<b>compiler/</b><br/>Python + Yosys"]
    T["<b>tile/</b><br/>the processor<br/>v0, v1, v2"]
    L["<b>hostlink/</b><br/>clock crossing<br/>(in progress)"]
    C -- "program" --> T
    L <-- "write, run, read" --> T
  end
  H["Host<br/>(PC, soft CPU)"] <-- "commands,<br/>results" --> L
```

## Parts

Each part is one folder. Read any of them on its own.

| Part | What it does | Built with | Checked by | State |
|---|---|---|---|---|
| [**tile/**](tile/) | Runs the program, 64 tests per clock | SystemVerilog | 2 UVM testbenches, assertions, planted bugs | Done in simulation |
| [**compiler/**](compiler/) | Turns Verilog into a tile program | Python, Yosys | Self-check on every compile, fuzzing | Done |
| [**hostlink/**](hostlink/) | Lets a host on a different clock queue work for the tile | SystemVerilog | UVM | Spec, on the `hostlink` branch |

## What is inside a part

Every hardware part has the same four folders.

```mermaid
flowchart LR
  rtl["<b>rtl/</b><br/>the design"] --> uvm["<b>uvm/</b><br/>proves it is correct"]
  rtl --> bench["<b>bench/</b><br/>quick checks and<br/>measurements"]
  uvm --> readme["<b>README.md</b><br/>diagram, how to run,<br/>results"]
  bench --> readme
```

| Folder | Holds | Answers |
|---|---|---|
| `rtl/` | The hardware, in synthesizable SystemVerilog | What is it? |
| `uvm/` | The UVM testbench: `agent/ env/ seq/ tests/ sva/`, one class per file | Is it correct? |
| `bench/` | Everything that runs the design **without** UVM: smoke tests, example designs, regression, planted-bug, synthesis and timing scripts | Does it boot? How big and how fast is it? |
| `docs/` | Longer notes and design reviews | Why is it built this way? |

## Try it

```bash
cd tile
bench/setup_tools.sh   # Yosys, Verilator, UVM into ~/tools (about 600 MB, no sudo)
make lockstep          # v1 against v0 on 200 random programs
make isa-regress       # the UVM tests
make help              # every target
```

## How it grows

`main` is the only long-lived branch. Each new part is built on its own short branch
(`hostlink`, then `ecc`, `axi`) and merged into `main` when its checks pass.

```mermaid
gitGraph
  commit id: "tile"
  commit id: "compiler"
  branch hostlink
  commit id: "spec"
  commit id: "rtl"
  commit id: "uvm"
  checkout main
  merge hostlink
  branch ecc
  commit id: "spec "
  checkout main
  merge ecc
```

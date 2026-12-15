# src

All the design and test code. The root holds only `README.md`, `Makefile`, `docs/`, `tools/` and `src/`.

| Folder | What it holds | Page |
|---|---|---|
| `components/tile/` | Runs a program on 64 lanes | [tile](components/tile/README.md) |
| `components/cluster/` | Starts several tiles together and copies rows between them | [cluster](components/cluster/README.md) |
| `components/hostlink/` | Lets a host on its own clock queue work for the cluster | [hostlink](components/hostlink/README.md) |
| `components/cpu/` | A small RISC-V computer (PicoRV32 core, vendored) | [cpu](components/cpu/README.md) |
| `components/compiler/` | Turns a Verilog design into a program per tile | [compiler](components/compiler/README.md) |
| `rtl/` | The components wired together: `system_cluster`, `system` and `lanesim` | [rtl](rtl/README.md) |
| `fw/` | The firmware the cpu runs in `lanesim` (C) | [fw](fw/README.md) |
| `uvm/` | UVM tests of the components together | [uvm](uvm/README.md) |

`rtl/`, `fw/` and `uvm/` are the top level, not components. Each component has its own
`README.md` (specification) and `docs/`. The four with RTL also have `rtl/`, `uvm/` (test plan)
and a `Makefile`; the compiler has `tests/` (test plan) and no `Makefile`: its tests run with
`python3 -m pytest`. Build and run from the root `Makefile` (`make help`) or inside a component.

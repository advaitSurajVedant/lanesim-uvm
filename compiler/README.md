# compiler: Verilog in, tile program out

**`lsc` turns a Verilog design into the program the [tile](../tile/) runs.**

```mermaid
flowchart LR
  V["Verilog"] --> Y["Yosys<br/>design → 4-input LUTs"]
  Y --> S["lsc<br/>give each signal a row,<br/>put LUTs in order"]
  S --> P["prog.hex<br/>the program"]
  S --> M["design_map_pkg.sv<br/>which row is which signal"]
  S -.-> K["self-check<br/>program model = netlist?"]
```

Every compile checks itself: a software model of the program must match the netlist.

| File | Job |
|---|---|
| `lsc.py` | Command line |
| `lanesim/netlist.py` | Runs Yosys, reads the LUT netlist |
| `lanesim/compile.py` | Allocates rows, orders instructions (`--banks 4` for tile v2) |
| `lanesim/isa.py` | Instruction format. Must match `tile/rtl/lanesim_pkg.sv` |
| `lanesim/model.py` | Software models used by the self-check |
| `lanesim/emit.py` | Writes the program and the design map |
| `fuzz_banks.py` | Random netlists through the bank allocator |

```bash
cd ../tile
make compile      # the default design
make fuzz-banks   # 300 random netlists
```

The instruction set is in [`tile/docs/isa.md`](../tile/docs/isa.md).

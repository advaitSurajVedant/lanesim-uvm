# compiler

**Turns a Verilog design into the program the [cluster](../cluster/README.md) runs.**

This page is the specification: what goes in, what comes out, and the steps in between.
What is tested, and how, is in [tests/README.md](tests/README.md).

Today the cluster is one tile, so the compiler writes one program for one tile. The instruction
format and the rules a program must keep are the tile's, and are defined in the
[tile's specification](../tile/README.md). This page only says how the compiler meets them.

## Interface

![What goes into the compiler and what comes out](docs/img/interface.svg)

```bash
python3 lsc.py --top <module> --out <folder> <file.v> ...
```

### Input

| Input | Meaning |
|---|---|
| Verilog files | The design. Synthesizable, one clock, rising edge |
| `--top` | The top module |
| `--out` | Folder for the output files |
| `--latency N` | Optional. Keep every read at least N slots after the write it needs, with NOPs if nothing else is ready. Default 1: the tile forwards results |
| `--check-cycles N` | Optional. Random cycles for the self-check. Default 200. 0 skips it |

The compiler refuses, with a message: more than one clock, a combinational loop, a signal with
no driver, a design that needs more than 1,024 rows or more than 1,024 instructions.

### Output

| File | For | What it is |
|---|---|---|
| `prog.hex` | The cluster | The program. One instruction per line as 20 hex digits, address 0 first |
| `design_map_pkg.sv` | The host | The design map as a SystemVerilog package |
| `map.json` | The host | The design map as JSON |
| `ref_lanes.sv` | Testbenches | 64 copies of the top module, one per lane, to compare the tile against |
| `prog.lst` | People | The program as a listing: every instruction with the signals it reads and writes |
| `program.json` | Tools | Every instruction and every used row as data. `docgen.py` draws figures from it |
| `netlist.json`, `synth.ys`, `yosys.log`, `stat.txt` | Debugging | What Yosys read and wrote |

### The design map

The design map tells the host which row is which signal.

| Entry | `design_map_pkg.sv` | Meaning |
|---|---|---|
| First flip-flop row | `FF_BASE` | The value for the tile's `cfg_ff_base` |
| Program length | `N_INSTR` | Instructions in `prog.hex` |
| Input rows | `IN_FIELD[]` | The row to write for each input bit, every cycle |
| Output rows | `OUT_FIELD[]` | The row to read for each output bit, after the run |
| Starting rows | `INIT_FIELD[]`, `INIT_VALUE[]` | Rows to write once before the first cycle, and their value |
| Names | `in_bit_name()`, `out_bit_name()` | The signal name of each bit, for messages |
| Checks | `out_bit_is_check()` | True for an output whose name starts with `fail`: a 1 means a rule of the design broke |

**Outputs show the values at the clock edge.** The host reads outputs after the run, but they
must show what a testbench would sample at the edge, before the flip-flops change. So for an
output that lives in a flip-flop row, `OUT_FIELD` points at the row that still holds the old
value.

### Row layout

| Rows | Hold |
|---|---|
| 0 to 7 | Constants. Even rows are all 0, odd rows all 1: one pair in each memory bank |
| 8 to `FF_BASE` - 1 | Inputs and LUT results |
| `FF_BASE` and up | Flip-flops, two rows each. `FF_BASE` is a multiple of 8 |

## Steps

![The steps inside the compiler](docs/img/steps.svg)

| Step | File | What it does |
|---|---|---|
| 1. Yosys | `lanesim/netlist.py` | Synthesizes the design into 4-input LUTs and plain D flip-flops |
| 2. Rows | `lanesim/compile.py` | Gives every signal a row. A flip-flop gets two |
| 3. Memory banks | `lanesim/compile.py` | Gives every row a memory bank so that no LUT reads two rows of the same one |
| 4. Order | `lanesim/compile.py` | Sorts the LUTs into levels so every LUT runs after the LUTs it reads |
| 5. Emit | `lanesim/emit.py`, `lanesim/isa.py` | Writes one instruction per LUT, then `EDGE`, and the output files |
| 6. Self-check | `lanesim/model.py` | Runs a model of the program and a model of the netlist on the same random inputs and compares every output |

### 1. Yosys

| Command | Why |
|---|---|
| `synth -flatten` | Generic synthesis into one flat module |
| `async2sync` | The tile samples at clock edges, so asynchronous resets become synchronous |
| `dffunmap` | Enables and resets become logic. Only plain D flip-flops remain |
| `abc -lut 4` | All logic becomes 4-input LUTs. One LUT becomes one instruction |

### 2. Rows

- A LUT that computes a flip-flop's next value writes straight into that flip-flop's next row.
- A flip-flop whose next value is not computed by a LUT of its own (it takes an input, a
  constant or another flip-flop) gets a **copy**: a 1-input LUT.

### 3. Memory banks

Two rows conflict if one LUT reads both. Giving every row one of 4 banks so that no two
conflicting rows share one is graph coloring with 4 colors. The compiler colors the
most-constrained row first (DSatur). Where that is not enough, the LUT reads a **bank copy**
instead: a 1-input LUT that copies the row into a free bank. Each input of a LUT then goes into
the source slot of its bank, and the truth table is permuted to match.

### 6. Self-check

The check runs before any RTL does. If the rows, the flip-flop pairs, the copies, the order or
the output rows were wrong, it fails first. A second check confirms that every LUT in the
program reads source *k* from memory bank *k*.

## Example

The 4-bit accumulator in `../tile/uvm/designs/acc`:

```
lsc: acc_checked: 24 LUTs + 11 copies, 15 flip-flops, 3 levels -> 38 instructions, 84 rows (ff_base 48), 2 bank copies
```

Part of its `prog.lst`:

```
   #  level  op   table  sources (row:signal)                     -> dst  computes
   5  L1   LUT  077f  8:in[0], 82:sum[0], 68:sum[1], 15:in[1]      -> 28  t28
  10  L1   LUT  cccc  0:0, 10:rst, 4:0, 6:0                        -> 50n  next was_rst (copy)
  35  L3   LUT  3022  72:sum[3], 10:rst, 36:t36, 14:en             -> 72n  next sum[3]
  36  L3   LUT  8e8e  72:sum[3], 18:in[3], 36:t36, 6:0             -> 40  carry
  37       EDGE        end of the simulated cycle: flip bank
```

`72n` is the next value of the flip-flop at row 72. `t28` is a wire Yosys made, named by its row.

## Run it

```bash
../tools/setup_tools.sh        # once: Yosys into ~/tools
cd ../tile && make compile     # the example design, into tile/build/acc/
cd ../compiler && python3 -m pytest
```

## Limits

- **One clock.** A design with two clocks is refused.
- **One tile.** At most 1,024 rows and 1,024 instructions. Splitting a design over several
  tiles is not designed yet (see the [cluster](../cluster/README.md)).
- **Memory banks are not balanced.** A row takes the lowest-numbered bank that no row read with
  it uses, so a design can run out of rows before the state memory is full.

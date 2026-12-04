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

## Splitting over tiles

**Planned. Not built yet.** A design that does not fit one tile is split for the
[cluster](../cluster/README.md), which defines mailbox rows and the exchange table.

| Step | What it does |
|---|---|
| Sinks | Every flip-flop and every output bit is a sink. Its cone is every LUT between it and the flip-flops and inputs it depends on |
| Fill | Sinks are taken in netlist order. A sink goes into the current tile with its whole cone. When the tile would be full, the next tile starts |
| Mailbox rows | A flip-flop read by a tile that does not own it becomes an input row of that tile and one exchange entry |
| Per tile | Each tile's share is compiled as a design of its own, by the steps above |

| Option | Meaning |
|---|---|
| `--tiles N` | Tiles in the cluster. A design that needs more is refused. Default 1 |
| `--tile-rows R`, `--tile-instr I` | Rows and instructions one tile may use. Smaller values force a split, for tests |

With `--tiles` above 1 the output folder holds one folder per tile (`tile0/`, `tile1/`, ...)
with that tile's program files, and for the cluster: `xchg.hex` (the exchange table),
`cluster_map_pkg.sv`, `map.json` and `ref_lanes.sv`.

## Run it

```bash
../tools/setup_tools.sh        # once: Yosys into ~/tools
cd ../tile && make compile     # the tile's test design, into tile/build/acc/
cd ../compiler && python3 -m pytest
```

## Limits

- **One clock.** A design with two clocks is refused.
- **One tile.** At most 1,024 rows and 1,024 instructions.
  [Splitting over tiles](#splitting-over-tiles) is specified and not built.
- **Memory banks are not balanced.** A row takes the lowest-numbered bank that no row read with
  it uses, so a design can run out of rows before the state memory is full.

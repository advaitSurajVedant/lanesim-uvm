# tile

**A processor that runs a program of LUT instructions on 64 lanes at once.**

This page is the specification: what goes in, what comes out, and how the tile is built.
What is tested, and how, is in [uvm/README.md](uvm/README.md).

## Interface

![The tile's ports](docs/img/interface.svg)

| Signal | Direction | Bits | Meaning |
|---|---|---:|---|
| `clk` | in | 1 | Clock. Everything happens on the rising edge |
| `rst_n` | in | 1 | Reset, active low, asynchronous |
| `prog_we`, `prog_addr`, `prog_wdata` | in | 1, 10, 75 | Write one instruction into program memory |
| `row_we`, `row_addr`, `row_wdata` | in | 1, 11, 64 | Write one row. `row_addr` is a [row field](#rows-and-lanes) |
| `row_re` | in | 1 | Read the row at `row_addr` |
| `row_rdata`, `row_rvalid` | out | 64, 1 | The row asked for 2 clocks earlier |
| `cfg_ff_base` | in | 10 | First flip-flop row. Even, and steady from one clock before `start` to `done` |
| `start` | in | 1 | One-clock pulse: run the program from address 0 |
| `busy` | out | 1 | A run is in progress |
| `done` | out | 1 | One-clock pulse when the run ends |
| `error` | out | 1 | The program broke a rule. Stays high until reset. See [Errors](#errors) |
| `cycles` | out | 32 | Runs that ended with `EDGE` since reset |

The host may write and read only while `busy` is low.

| Parameter | Default | Meaning |
|---|---:|---|
| `LANES` | 64 | Bits per row, which is tests per run |
| `PROG_DEPTH` | 1,024 | Instructions in program memory |
| `FWD` | `5'b11111` | One bit per forwarding path. Only testbenches change it, to plant bugs |
| `TT_COPIES` | 4 | Copies of the truth-table register, to keep its fanout low |

### How a host uses it

Once, after reset:

1. Write the program.
2. Write the starting value of every row the program expects to be set: constants, and both rows
   of every flip-flop pair.

Then, for every clock cycle of the design:

1. Write the input rows.
2. Pulse `start` and wait for `done`.
3. Read the output rows.

## Rows and lanes

The state memory has **1,024 rows of 64 bits**. A row holds one signal of the design. Bit *i* of
every row belongs to test *i*, called lane *i*. Lanes never affect each other.

Instructions and the host name a row with an 11-bit **row field**: `{nb, addr[9:0]}`.

| Field | Bits | Meaning |
|---|---:|---|
| `addr` | 10 | The row |
| `nb` | 1 | Only for flip-flop rows: 0 = the flip-flop's current value, 1 = its next value |

## Instructions

One instruction is 75 bits.

```
 74   71 70            55 54     44 43     33 32     22 21     11 10      0
+-------+----------------+---------+---------+---------+---------+---------+
|  op   |       tt       |  src3   |  src2   |  src1   |  src0   |   dst   |
+-------+----------------+---------+---------+---------+---------+---------+
    4           16           11        11        11        11        11
```

`src3..src0` and `dst` are row fields.

| `op` | Name | What it does |
|---|---|---|
| `0x0` | `NOP` | Nothing |
| `0x1` | `LUT` | `row[dst] = tt[{src3, src2, src1, src0}]`, separately in every lane |
| `0x2` | `EDGE` | The design's clock edge: every flip-flop takes its next value. The run ends and `done` pulses |
| `0x3` to `0x5` | | Reserved |

`tt` is the truth table of a 4-input LUT. In lane *j* the four source bits form a number, with
`src0` as the lowest bit, and the result is that bit of `tt`.

The code that defines this format is [`rtl/tile_pkg.sv`](rtl/tile_pkg.sv).

## Flip-flops and the `bank` bit

All flip-flops of a design change at the same instant, but the tile computes one LUT at a time.
So a flip-flop has **two rows**: its current value and its next value. A LUT that reads the
flip-flop reads the current row. The LUT that computes its next value writes the other row.
`EDGE` then swaps the meaning of the two rows. No data is copied.

Rows at or above `cfg_ff_base` are flip-flop rows. They come in pairs `{2k, 2k+1}`. A 1-bit
register `bank` says which row of every pair is current, and `EDGE` flips it:

```
physical row = {addr[9:1], addr[0] ^ ((addr >= cfg_ff_base) & (bank ^ nb))}
```

Example, a flip-flop at rows 48 and 49:

| | `bank` | `{nb=0, 48}` reads | `{nb=1, 48}` writes |
|---|---:|---|---|
| Cycle n | 0 | row 48 | row 49 |
| Cycle n+1, after `EDGE` | 1 | row 49 | row 48 |

The program is the same in every cycle. Only `bank` changes.

A LUT whose `dst` is a flip-flop row must use `nb = 1`. Writing a current value would change what
later LUTs in the same cycle read.

## Memory banks

The state memory is 4 RAMs of 256 rows, called memory banks, so that the 4 sources of a LUT can
be read in the same clock with one read port each.

| Rule | |
|---|---|
| The memory bank of a row | `addr[2:1]` |
| Source *k* of a `LUT` | Must be a row of memory bank *k* |
| `dst` | Any row |

Both rows of a flip-flop pair differ only in `addr[0]`, so they are in the same memory bank.

## Errors

| The program | The tile |
|---|---|
| Has an unknown opcode | Runs it as `NOP` and sets `error` |
| Has a `LUT` with a source outside its memory bank | Sets `error`. That LUT's result is undefined |
| Reaches the last word of program memory without `EDGE` | Ends the run, pulses `done` and sets `error`. `bank` and `cycles` do not change |

## Timing

| | Clocks |
|---|---:|
| A run of N instructions (the last is `EDGE`): `busy` is high for | N + 9 |
| The same run, from `start` to `done` | N + 10 |
| `row_re` to `row_rvalid` | 2 |

The tile issues one instruction per clock. The 9 extra clocks are the pipeline emptying after
`EDGE` has issued.

![A short program in the pipeline, clock by clock](docs/img/timing.svg)

## Inside

![The modules of the tile](docs/img/blocks.svg)

| Module | Stages | Job |
|---|---|---|
| [`tile_fetch`](rtl/tile_fetch.sv) | PC, IF1, IF2 | Program memory. Reads one instruction per clock, stops at `EDGE` |
| [`tile_decode`](rtl/tile_decode.sv) | DEC1, DEC2 | Turns row fields into physical rows. Checks the memory bank rule |
| [`tile_read`](rtl/tile_read.sv) | RD1, RD2, OP | Collects the 4 operands: from the state memory, or from a result on its way there |
| [`tile_execute`](rtl/tile_execute.sv) | EX, WB | Looks up the truth table in every lane |
| [`tile_state`](rtl/tile_state.sv) | | The 4 memory banks and the host's row port |
| [`tile_ctrl`](rtl/tile_ctrl.sv) | | `busy`, `done`, `error`, `bank`, `cycles` |
| [`tile`](rtl/tile.sv) | | Connects the modules. No logic of its own |
| [`tile_sdp_ram`](rtl/tile_sdp_ram.sv) | | The RAM used for program memory and for each memory bank |

Signals between modules carry the name of the stage that drives them (`if2_`, `dec2_`, `op_`,
`ex_`, `wb_`). The compile order is in [`rtl/tile.f`](rtl/tile.f).

### The pipeline

![The pipeline, stage by stage](docs/img/pipeline.svg)

Every RAM access has a stage of its own, and so does the RAM's output register. That keeps the
logic between two registers short: the longest path is 6 gates.

**Forwarding.** A LUT writes its result 9 clocks after it issues. The state memory only has the
result for an instruction issued 6 or more slots later. An instruction 1 to 5 slots later takes
the result from the pipeline instead:

| Slots after the writer | The reader takes the result in | From |
|---:|---|---|
| 1 | EX | WB |
| 2 | OP | WB |
| 3 | RD2 | WB |
| 4 | RD2 | The result before WB |
| 5 | RD2 | The one before that |
| 6 or more | | The state memory |

A later stage overrides an earlier one, and later stages see younger results, so the youngest
write wins.

## Numbers

| | Value | From |
|---|---:|---|
| LUTs | 2,086 | `make synth` (Yosys `synth_xilinx`, AMD 7 series) |
| Flip-flops | 1,554 | `make synth` |
| Block RAM | 4 RAMB36 + 5 RAMB18 | `make synth` |
| Longest path between registers | 6 gates | `make depth` (unit delay per gate, not timing) |
| Example design: clocks per simulated cycle | 48 to run + 24 for host I/O | `make perf`, counted by the UVM driver |

The example design is the 4-bit accumulator in `uvm/designs/acc`, 38 instructions.

One module per group of stages costs 39 LUTs: the same RTL as a single module was 2,047 LUTs.
Flip-flops, RAM and the longest path are the same.

## Run it

```bash
../tools/setup_tools.sh   # once: Yosys, Verilator, UVM into ~/tools
make compile              # the example design becomes a program in build/acc/
make isa-regress          # UVM: random and directed programs
make regress              # UVM: the example design on the tile against its own RTL
make synth                # LUTs, flip-flops, block RAM
make depth                # gates on the longest path into every register
make help                 # every target
```

## Limits

- **No clock frequency.** The tile is synthesized but not placed and routed.
- **One design per tile.** 1,024 rows and 1,024 instructions. A larger design needs the [cluster](../cluster/README.md).
- **Host I/O takes 24 of 72 clocks** per simulated cycle on the example design. The [hostlink](../hostlink/README.md) is meant to cut that.

## How it got here

The tile was built in three steps. Each has a design review that is frozen at its date.

| Review | Step | Why |
|---|---|---|
| [001](docs/reviews/001-v0-single-cycle-tile/README.md) | One stage, one instruction per clock | Simple enough to trust by reading |
| [002](docs/reviews/002-v1-pipeline/README.md) | 6 stages around block RAM, with a bypass | Fits FPGA block RAM |
| [003](docs/reviews/003-v2-banked-pipeline/README.md) | 10 stages, 4 memory banks, forwarding in 3 stages | Half the logic depth, a quarter of the state memory |

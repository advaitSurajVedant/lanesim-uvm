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
| `prog_we`, `prog_addr`, `prog_wdata` | in | 1, log2(`PROG_DEPTH`) = 10, `IW` = 75 | Write one instruction into program memory |
| `row_we`, `row_addr`, `row_wdata` | in | 1, `RW` = 11, 64 | Write one row. `row_addr` is a [row field](#rows-and-lanes) |
| `row_re` | in | 1 | Read the row at `row_addr` |
| `row_rdata`, `row_rvalid` | out | 64, 1 | The row asked for `ROW_RD_LAT` = 4 clocks earlier |
| `cfg_ff_base` | in | `AW` = 10 | First flip-flop row. Even, and steady from one clock before `start` to `done` |
| `start` | in | 1 | One-clock pulse: run the program from address 0 |
| `busy` | out | 1 | A run is in progress |
| `done` | out | 1 | One-clock pulse when the run ends |
| `error` | out | 1 | The program broke a rule. Stays high until reset. See [Errors](#errors) |
| `cycles` | out | 32 | Runs that ended with `EDGE` since reset |

The host may write and read only while `busy` is low. Once after reset it writes the program and
the starting value of every row the program expects. Then, for every clock cycle of the design,
it writes the input rows, pulses `start`, waits for `done` and reads the output rows.

| Parameter | Default | Meaning |
|---|---:|---|
| `LANES` | 64 | Bits per row, which is tests per run |
| `PROG_DEPTH` | 2^`AW` = 1,024 | Instructions in program memory |
| `MIN_DIST` | 4 | Slots from a `LUT` that writes a row to the first `LUT` that may read it, 1 to 6. See [Read-after-write distance](#read-after-write-distance). Another value fails elaboration |
| `TT_COPIES` | 4 | Copies of the truth-table register, to keep its fanout low |
| `BUGS` | 0 | One bit per planted bug: the row port, the forwarding of results 4 and 5 slots old, the read-after-write check, the top bit of a row's address on the way to the state memory (`tile_pkg`). Only testbenches change it |

The row address width `AW` in `tile_pkg` is chosen when the tile is built, not by a parameter:
the macro `LANESIM_AW`, default 10. `make AW=<n>` sets it for every target and builds under
`build/aw<n>/`; without it, `AW` is 10 and the paths are `build/...`. Widths and depths on this
page are at the default. The tile builds for `AW` 10 to 12; another value stops the build.
`make synth` and `make fmax` also define `LANESIM_AW_TRIAL`, which allows 13 and 14. No
simulation target defines it, so no testbench is built at 13 or 14.

| `AW` | Rows | Row field `RW` | Instruction `IW` | Compare halves, high + low | Compare tables, entries |
|---:|---:|---:|---:|---|---|
| 10 | 1,024 | 11 | 75 | 5 + 5 | 32, 32, 32 |
| 11 | 2,048 | 12 | 80 | 6 + 5 | 64, 64, 32 |
| 12 | 4,096 | 13 | 85 | 6 + 6 | 64, 64, 64 |
| 13, synthesis only | 8,192 | 14 | 90 | 7 + 6 | 128, 128, 64 |
| 14, synthesis only | 16,384 | 15 | 95 | 7 + 7 | 128, 128, 128 |

`RW` = `AW` + 1, `IW` = 4 + 16 + 5 x `RW`. The compare halves are in [Pipeline](#pipeline).

## Rows and lanes

The state memory has **2^`AW` rows of 64 bits**, 1,024 at the default. A row holds one signal of the design. Bit *i* of
every row belongs to test *i*, called lane *i*. Lanes never affect each other.

Instructions and the host name a row with an `RW`-bit **row field**: `{nb, addr[AW-1:0]}`.

| Field | Bits | Meaning |
|---|---:|---|
| `addr` | `AW` | The row |
| `nb` | 1 | Only for flip-flop rows: 0 = the flip-flop's current value, 1 = its next value |

## Instructions

One instruction is `IW` bits, 75 at the default. The figure is at the default; every row field is `RW` bits.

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
physical row = {addr[AW-1:1], addr[0] ^ ((addr >= cfg_ff_base) & (bank ^ nb))}
```

The program is the same in every cycle. Only `bank` changes.

A LUT whose `dst` is a flip-flop row must use `nb = 1`. Writing a current value would change what
later LUTs in the same cycle read.

## Memory banks

The state memory is 4 RAMs of 2^(`AW` - 2) rows (256 at the default), called memory banks, so that the 4 sources of a LUT can
be read in the same clock with one read port each.

| Rule | |
|---|---|
| The memory bank of a row | `addr[2:1]` |
| Source *k* of a `LUT` | Must be a row of memory bank *k* |
| `dst` | Any row |

Both rows of a flip-flop pair differ only in `addr[0]`, so they are in the same memory bank.

## Read-after-write distance

| Rule | |
|---|---|
| A `LUT` that reads a row | Must issue at least `MIN_DIST` slots after the `LUT` that writes it in the same run. Default 4 |
| A slot | One instruction of the run: `LUT`, `NOP`, `EDGE` or an unknown opcode |
| Rows compared | Physical rows, after the `bank` bit. The current and next rows of a flip-flop are different rows |
| Who keeps it | The compiler (`--latency`, default 4). The tile checks it, see [Errors](#errors) |

## Errors

| The program | The tile |
|---|---|
| Has an unknown opcode | Runs it as `NOP` and sets `error` |
| Has a `LUT` with a source outside its memory bank | Sets `error`. That LUT's result is undefined |
| Has a `LUT` that reads a row fewer than `MIN_DIST` slots after the `LUT` that writes it | Sets `error`. That LUT's result is undefined |
| Reaches the last word of program memory without `EDGE` | Ends the run, pulses `done` and sets `error`. `bank` and `cycles` do not change |

## Timing

| | Clocks |
|---|---:|
| A run of N instructions (the last is `EDGE`): `busy` is high for | N + 9 |
| The same run, from `start` to `done` | N + 10 |
| `row_re` to `row_rvalid` (`ROW_RD_LAT` in `tile_pkg`) | 4 |
| `row_we` to the row written in its memory bank | 2 |

The 9 extra clocks are the pipeline emptying after `EDGE` has issued. The host may access a row
in the clock before `start` and in the first clock after `busy` falls.

## Pipeline

![The pipeline, stage by stage](docs/img/pipeline.svg)

One instruction issues per clock and passes through 10 stages. Every RAM access has a stage of
its own, and so does the RAM's output register, so the longest path between two registers is
6 gates.

| Module | Stages | Job |
|---|---|---|
| [`tile_fetch`](rtl/tile_fetch.sv) | PC, IF1, IF2 | Program memory. Reads one instruction per clock, stops at `EDGE` |
| [`tile_decode`](rtl/tile_decode.sv) | DEC1, DEC2 | Turns row fields into physical rows. Checks the memory bank rule |
| [`tile_read`](rtl/tile_read.sv) | RD1, RD2, OP | Collects the 4 operands |
| [`tile_execute`](rtl/tile_execute.sv) | EX, WB | Looks up the truth table in every lane |
| [`tile_state`](rtl/tile_state.sv) | P, T | The 4 memory banks and the host's row port |
| [`tile_ctrl`](rtl/tile_ctrl.sv) | | `busy`, `done`, `error`, `bank`, `cycles` |
| [`tile`](rtl/tile.sv) | | Connects the modules. No logic of its own |

**Hazards.** A result reaches the state memory 9 clocks after its instruction issues, so an
instruction 1 to 5 slots behind the writer would read the old row. For a distance from
`MIN_DIST` to 5 the tile forwards the result: in RD2 for 3 to 5, in OP for 2, in EX for 1. The
youngest write wins. With the default, 4, only the two paths into RD2 exist. A distance below
`MIN_DIST` has no path: the same row compare (writer valid and writing, destination equals
source) is registered, ORed behind the reader and sets `error` when the reader is in WB. Only a
`LUT` counts as a reader. The program must keep the rule; the compiler does.

**The compare with `cfg_ff_base`.** The bank rule needs `addr >= cfg_ff_base` for every row
field. A comparator of `AW` bits would be the longest path, so the compare is split into two
halves of the address: the low half is `AW` / 2 bits, rounded down, the high half the rest. Three
tables hold the compare for every value v of a half: v > and v == the high half of `cfg_ff_base`
(2^high entries each), and v >= its low half (2^low entries). They are loaded from `cfg_ff_base`
on every clock while the tile is idle, so a lookup is a mux. Then `addr >= cfg_ff_base` is
`gt[high] | (eq[high] & ge[low])`. DEC1 and stage T of the row port look the halves up; DEC2 and
the clock after T combine them and flip `addr[0]`.

**Row port.** Stage P registers `row_we`, `row_re`, `row_addr` and `row_wdata`, with no logic in
front. Stage T registers the row's compare with `cfg_ff_base` (from the same tables as DEC1), the
valid bits and the write data. The flip of `addr[0]` by `bank` is done after T. While T holds an
access, the memory banks serve the host; otherwise they serve the pipeline. An access in the
clock before `start` reaches T before the first instruction reaches DEC2, so the two never share
a clock.

## Numbers

| | Value | From |
|---|---:|---|
| LUTs | 1,378 | `make synth` (Yosys `synth_xilinx`, AMD 7 series), 2026-12-05 |
| Flip-flops | 1,715 | `make synth`, 2026-12-05 |
| Block RAM | 4 RAMB36 + 5 RAMB18 | `make synth` |
| Longest path between registers | 6 gates | `make depth` (unit delay per gate, not timing), 2026-12-05 |
| Clock speed, placed and routed (estimate) | 164 to 165 MHz | `make fmax`, 2026-12-05, 2 seeds |
| Slowest path | program memory output, one LUT, a flip-flop in IF2: 6.09 ns | `make fmax` |
| ECP5 cells | 3,028 LUT4, 2,189 flip-flops, 13 block RAMs (DP16KD) | `make fmax` |
| Clocks per simulated cycle, test design | 48 running + 26 host I/O = 74 | `make perf`, 2026-12-05 |

The clock speed comes from nextpnr for a Lattice ECP5-85 (speed grade 8) with no I/O pads, so paths to and from the ports are not counted. It is the tool's estimate, not a measurement on a board.

**By `AW`.** Measured 2026-12-09 with `make synth AW=<n>` and `make fmax AW=<n>` (`AW` 13 and 14
build only for these two targets, with `LANESIM_AW_TRIAL`). Clock speed is nextpnr's estimate on
seeds 1 and 2.

| `AW` | Rows | LUTs | Flip-flops | Block RAM (AMD) | Clock, ECP5 (estimate) | ECP5 cells: LUT4, flip-flops, DP16KD | Slowest path, seed 1 |
|---:|---:|---:|---:|---|---|---|---|
| 10 | 1,024 | 1,378 | 1,715 | 4 RAMB36 + 5 RAMB18 | 164.2, 165.3 MHz | 3,028, 2,189, 13 | 6.09 ns: the program memory's output to the IF2 instruction register |
| 11 | 2,048 | 1,643 | 1,810 | 4 RAMB36 + 9 RAMB18 | 166.5, 165.5 MHz | 3,366, 2,301, 17 | 6.01 ns: a state memory bank's output to `u_read` |
| 12 | 4,096 | 1,812 | 1,873 | 18 RAMB36 | 140.9, 147.1 MHz | 3,700, 2,382, 36 | 7.10 ns: the program memory's output to the IF2 instruction register |
| 13 | 8,192 | 2,568 | 2,033 | 36 RAMB36 | 117.9, 116.1 MHz | 5,014, 2,559, 72 | 8.48 ns: the program memory's output to the IF2 instruction register |
| 14 | 16,384 | 2,933 | 2,129 | 76 RAMB36 | 90.5, 95.4 MHz | 5,580, 2,672, 152 | 11.06 ns: the program memory's output to the IF2 instruction register |

Every count includes the program memory of 2^`AW` instructions (the default `PROG_DEPTH`). From
`AW` 12 the slowest path on seed 1 is the program memory's read into IF2, whose block RAMs grow
with the depth and the instruction width. At `AW` 10 every number equals the one before step 3
(`make fmax` on the starting commit: 164.2 and 165.3 MHz, 3,028 LUT4). The SRL count (shift
registers) is 47 at `AW` 10 and one more per step of `AW`.

## Run it

```bash
../../../tools/setup_tools.sh # once: Yosys, Verilator, UVM into ~/tools
make compile              # the test design becomes a program in build/acc/
make isa-regress          # UVM: random and directed programs
make regress              # UVM: the test design on the tile against its own RTL
make synth                # LUTs, flip-flops, block RAM
make depth                # gates on the longest path into every register
make fmax                 # clock speed on a Lattice ECP5-85 (place and route)
make fwd-sweep            # MIN_DIST 1 to 6: LUTs, flip-flops, clock speed, program lengths
make AW=12 isa-regress    # any target for a tile with AW = 12, in build/aw12/
make help                 # every target
```

## Limits

- **Clock speed is an estimate.** The tile is placed and routed by an open tool (nextpnr), not by the vendor's, and has not run on a board.
- **One design per tile.** 2^`AW` rows and `PROG_DEPTH` instructions, 1,024 each at the default. A larger design needs the [cluster](../cluster/README.md).
- **Host I/O is one row per clock**, between runs. Through the [hostlink](../hostlink/README.md) on a cluster wired to 2 tiles the host I/O costs 22 clocks per simulated cycle of the accumulator, not 39 (`make perf` at the [top level](../../rtl/README.md#numbers), 2026-12-05).

## Decisions

| Decision | Choice | Why |
|---|---|---|
| Registers on the row port | Two stages, P and T. A row read takes 4 clocks | Cost: 2 clocks per simulated cycle (72 to 74 on the test design, `make perf`) and 158 flip-flops (1,554 to 1,712, `make synth`). Benefit: the cluster with 2 tiles goes from 83 MHz to 148 to 157 MHz (`make fmax`, 2026-12-05) |
| Forwarding | `MIN_DIST` = 4: forward results 4 and 5 slots old; a closer read sets `error` | The smallest tile that added no NOP to any test design: 2,110 to 1,378 LUTs (-35%) for 3 more flip-flops, and the same clock speed within seed noise. Table below |

`make fwd-sweep`, 2026-12-05. LUTs and flip-flops from `tools/synth.sh`, clock speed from
`tools/fmax.sh` (ECP5-85, 2 seeds, an estimate), program length from the compiler at
`--latency` = `MIN_DIST`, with the NOPs it added.

| `MIN_DIST` | Forwarding kept | LUTs | Flip-flops | Clock speed, MHz | `acc` | `acc_checked` | `acc_bug` | `mac12` |
|---:|---|---:|---:|---:|---:|---:|---:|---:|
| 1 | 1 to 5 | 2,110 | 1,712 | 165.4, 167.6 | 12 (+0) | 38 (+0) | 39 (+0) | 464 (+0) |
| 2 | 2 to 5 | 1,885 | 1,713 | 170.1, 165.4 | 12 (+0) | 38 (+0) | 39 (+0) | 464 (+0) |
| 3 | 3 to 5 | 1,638 | 1,714 | 169.7, 165.3 | 12 (+0) | 38 (+0) | 39 (+0) | 464 (+0) |
| 4 | 4 to 5 | 1,378 | 1,715 | 164.2, 165.3 | 12 (+0) | 38 (+0) | 39 (+0) | 464 (+0) |
| 5 | 5 | 1,380 | 1,715 | 165.2, 162.0 | 14 (+2) | 38 (+0) | 39 (+0) | 464 (+0) |
| 6 | none | 1,131 | 1,587 | 163.2, 163.1 | 16 (+4) | 38 (+0) | 39 (+0) | 464 (+0) |

- The flip-flops a removed path saves go to the check, which keeps the source rows of RD2 and OP
  for its compares. Only `MIN_DIST` = 6 has no compare there.
- `MIN_DIST` = 5 saves nothing over 4 (1,380 against 1,378 LUTs). The mux in RD2 then has 2
  inputs, not 3, and both fit one 6-input LUT per bit.
- Worst case, an estimate: a design that is one chain of LUTs has nothing to put between a write
  and its read. Each LUT then needs `MIN_DIST` slots, so the program is up to `MIN_DIST` times as
  long as with `MIN_DIST` = 1.
- LUTs saved do not add tiles on an ECP5-85. A tile uses 13 of its 208 block RAMs (`make fmax`
  cell counts), so 16 tiles fit by block RAM. By logic, 3,028 of 83,640 LUT4 cells, 27 would fit.

## How it got here

The tile was built in three steps. Each has a design review that is frozen at its date.

| Review | Step | Why |
|---|---|---|
| [001](docs/reviews/001-v0-single-cycle-tile/README.md) | One stage, one instruction per clock | Simple enough to trust by reading |
| [002](docs/reviews/002-v1-pipeline/README.md) | 6 stages around block RAM, with a bypass | Fits FPGA block RAM |
| [003](docs/reviews/003-v2-banked-pipeline/README.md) | 10 stages, 4 memory banks, forwarding in 3 stages | Half the logic depth, a quarter of the state memory |

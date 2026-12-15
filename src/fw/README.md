# fw: the firmware of lanesim

**The C program the [cpu](../components/cpu/README.md) runs in [`lanesim`](../rtl/README.md#lanesim):
it takes the compiled design from the input stream, loads it into the tiles, runs a number of
steps with random inputs and reports on the status pins.**

This is top-level code, not a component. One firmware serves every design: the design is not
linked in, it arrives in the stream. What any program for this CPU needs (the start code, the
linker script, the register addresses) is the cpu's, in
[`components/cpu/sw/`](../components/cpu/README.md#software).

**State: version 2 (software interface of the [sizes proposal](../../docs/proposals/sizes.md#step-2-in-detail-software-interface-version-2), 2026-12-08) built (`make fw`) and run in the machine's tests of [`src/uvm/`](../uvm/README.md), which judge `lanesim` against the design's RTL in Verilator: 24 of 24 tests pass on seeds 1 and 2, 0 mismatches, and the 5 sizes words the accept rule refuses end with code 1, detail 2 before any command (`ls_sizes_test`), 2026-12-09.**

## What it does

| # | Step | Reads from the stream | Sends to the hostlink |
|---:|---|---|---|
| 1 | **Load** the image, word by word, as it arrives. Its sizes word must fit `SIZES` (see below) | Every word of the [image](../components/compiler/README.md#the-image) | For each tile: `LOAD_PROG` of every instruction, then `LOAD_FF_BASE`. `LOAD_XCHG` of every entry (2 words), then `LOAD_XCHG_LEN`. `WRITE` of every starting row, all 0 or all 1. The order of `system_controller.do_load` |
| 2 | **Keep the map**: the input rows and output rows go into two arrays in RAM | The image's input and output rows | |
| 3 | **Check** the image's last word, the sum | The sum | |
| 4 | Take the **plan** | 3 words: `seed`, `steps`, `run_max` | |
| 5 | **Steps**, `steps` times | | `WRITE` of every input row; one `RUN` of N; `READ` of every output row |
| 6 | **Report** on `done`, `pass`, `fail`, `value` | | |

The firmware reads `SIZES` once, before the image's sizes word. Its limits on the image come
from it (see Reports), so one binary serves every configuration of the machine.

**One binary for every `AW`.** `make AW=<n>` builds the machine with tiles of 2^n rows (10 to
12) under `build/aw<n>/`, but the firmware only in `build/fw/`, for every `AW`. The machine of
`AW` 11 and 12 loads that file. Checked on 2026-12-09:

| Check | Result |
|---|---|
| sha256 of `build/fw/lanesim_fw.hex`, before the `AW` work (commit 3d27e25, `make fw`) | `f84eb12f3d2f6bbe11fce36e67b4647594d8ebb41d2acdf9d44fa333c5c27fab` |
| Same, after `make regress AW=12 SEED=1` and `SEED=2` in the new tree | The same |
| What the machine's testbench loads | `build/fw/lanesim_fw.hex` at every `AW` (`tb_lanesim_top.sv`; `+FW` only in the fault and mirror tests) |
| The machine's tests at `AW` 12 | `make regress AW=12`, seeds 1 and 2: 27 of 27 machine tests passed each (`mac12x6`'s 3 included), 0 mismatches. K0 compares every load of `SIZES` with the machine's word (`0x0C0C_C002` on 2 tiles) |
| The machine's tests at `AW` 11 | `make regress AW=11 SEED=1`: 24 of 24 machine tests passed, 0 mismatches (`SIZES` `0x0B0B_B002` on 2 tiles) |

It accepts an image whose sizes word fits `SIZES`:

| Field of the sizes word | Rule | Why |
|---|---|---|
| Tiles (10:0), `AW` (15:12) | Equal to the machine's | They change what the image's words mean |
| log2 of the program depth (20:16), of the copy table depth (28:24) | At most the machine's | A depth is only a limit: an image compiled for a smaller depth fits |
| Every other bit | Equal to the machine's (0) | A reserved bit that is set is refused |

Any other image ends with code 1, detail 2, before the first `LOAD`. The test is shifts, masks and
compares: the bits outside the two depth fields are compared whole, then each depth field.

The map is the only part of the image the CPU keeps. So the CPU's RAM limits the number of
input and output bits of the design, not its size: `LS_MAX_IN` = 256 input rows and
`LS_MAX_OUT` = 256 output rows, 2 KB of RAM. Everything else passes through.

### One step

1. For every input row, in the image's order: on a row with `first` = 1, draw one 64-bit value
   from the generator (low word, then high word); `WRITE` it to this row and to every next row
   of the same input bit. One bit per lane: about half the lanes see a 1.
2. Draw one word r; N = (r AND (`run_max` - 1)) + 1, so N is 1 to `run_max`. `run_max` is a
   power of two because the firmware has no divide. `RUN` N.
3. Take the `RUN`'s result: `error` must be 0, and `cycles` must equal the sum of every N since
   the reset.
4. `READ` every output row, in the image's order, with at most 8 results not yet taken. Add each
   row to the sum: its low word, then its high word, in order.
5. If a row of a check output (`check` = 1, an output named `fail*`) is not 0, stop with code 4
   after the step's last `READ`.

The firmware never compares an output with an expected value. It has none.

### The generator and the sum

Stage 2's testbench computes the same values, so these are exact. All variables are `unsigned`
(32 bits).

| | Definition |
|---|---|
| Generator, start | `x = seed ? seed : 0x2545F491u;` |
| Generator, next word | `x ^= x << 13; x ^= x >> 17; x ^= x << 5; return x;` |
| Sum of a word w | `s = (s << 5) + (s >> 27) + w;` (a left rotation by 5, then an add), starting from `s = 0` |

The image's sum word is this sum over every word before it, from the image's first word. The
steps' sum starts again at 0 and takes every row read, low word then high word.

## The stream it expects

| Words | What | From |
|---|---|---|
| The image | The compiled design, [format](../components/compiler/README.md#the-image) | `lsc.py` writes `image.hex` |
| 3 | The plan: `seed`, `steps`, `run_max` | Whoever runs the test. Not part of the image |

The firmware reads `IN_DATA` with whole-word loads only (`IN_DATA` is a `volatile unsigned`):
a narrower load also takes a whole word. A read with no word offered waits forever. There is no
end marker: the counts in the image say how many words follow.

### Reset

A reset restarts the firmware at address 0. The RAM is not reloaded: the firmware has no `.data`
(the start code clears `.bss`), so it does not depend on what it changed before. After a reset
the stream must start again from the image's first word, and the design is loaded again.

## The driver: `lanesim.h`, `lanesim.c`

The driver owns the hostlink's command encoding. `hostlink_regs` sits at `0x8000_0000` on the
CPU's external bus; its registers are the [hostlink's](../components/hostlink/README.md#registers),
version 2. `CMD0` to `CMD2` hold the data and keep it between commands; a store to `CMD3`
pushes. So a command stores only the data registers whose bits it uses, and there is one
function per load kind.

| Function | Does | Stores |
|---|---|---|
| `ls_load_instr(tile, addr, w0, w1, w2)` | `LOAD_PROG`: one instruction as bits 31:0, 63:32, 95:64 | `CMD0`, `CMD1`, `CMD2`, `CMD3`: 4 |
| `ls_load_ff_base(tile, row)` | `LOAD_FF_BASE`: a tile's first flip-flop row (low bits) | `CMD0`, `CMD3`: 2 |
| `ls_load_entry(addr, src, dst)` | `LOAD_XCHG`: a copy entry as its source word and its destination word (bits 57:0) | `CMD0`, `CMD1`, `CMD3`: 3 |
| `ls_load_len(n)` | `LOAD_XCHG_LEN`: the copy table's length (low bits) | `CMD0`, `CMD3`: 2 |
| `ls_write(tile, field, lo, hi)` | `WRITE` a row (bits 63:0) | `CMD0`, `CMD1`, `CMD3`: 3 |
| `ls_run(n)` | `RUN` n simulated cycles (bits 31:0) | `CMD0`, `CMD3`: 2 |
| `ls_read(tile, field)` | `READ` a row | `CMD3`: 1 |
| `ls_take(&lo)` | Take the oldest result: returns bits 63:32, puts 31:0 in `lo` | 2 loads (`RSP0`, `RSP1`) |

The data bits a command does not use hold what an earlier command left; the cluster and the
hostlink do not read them.

A push waits while the command FIFO is full, a take while no result waits. The hostlink holds
24 unread results (8 in its return buffer, 16 in its result FIFO). A program that has pushed 24
`READ`s or `RUN`s without taking a result waits forever on its next push. The firmware never has
more than 8 untaken.

## Reports

At the end the firmware writes `value`, then sets `done` with `pass` or with `fail`. It stops at
the first failure.

| Pins | `value` | Meaning | Question ([README](../../README.md#two-questions)) |
|---|---|---|---|
| `done`, `pass` | The sum of every row read | Every step ran; no check of the design fired | Question 1 is answered by stage 2's testbench, which computes the same sum from Verilator. For a user the sum is a fingerprint: the same image and plan give the same sum |
| `done`, `fail` | `{code[3:0], detail[27:0]}` | See below | See below |

| Code | Meaning | Detail | Question |
|---:|---|---|---|
| 1 | The image is not valid | 1 first word (not `LSM2`), 2 the sizes word does not fit `SIZES` (another tile count or `AW`, a depth above the machine's, or a reserved bit set), 3 instructions of a tile (above the program depth of `SIZES`), 4 exchange entries (above the table depth of `SIZES`), 5 starting rows (above tiles x 2^`AW` of `SIZES`), 6 input rows (above `LS_MAX_IN`, or the first row has `first` = 0), 7 output rows (above `LS_MAX_OUT`), 8 the sum | Use of LaneSim |
| 2 | The plan is not valid | 2 `steps` is 0 or above 2^28 - 1; 3 `run_max` is not a power of two | Use of LaneSim |
| 3 | A `RUN` came back with `error` = 1 or a wrong `cycles` | The step, from 1 | 1: LaneSim, or the image it was given |
| 4 | A check of the design fired: a `fail*` output row was not 0 | The step, from 1 | 2: the design |

Codes 1 and 2 end the run before any `RUN`. The sum check comes after the image's last load,
before the plan.

## Sizes

Measured with `make fw` (riscv64-unknown-elf-gcc 13.2, `-O2`), from `size build/fw/lanesim_fw.elf`,
2026-12-09. Version 1 in brackets.

| Section | Bytes | What |
|---|---:|---|
| text | 2,156 (1,976) | Code and constants. One driver function per load kind; the accept rule of the sizes word |
| data | 0 (0) | None: a reset needs no reload |
| bss | 2,060 (2,060) | The two row arrays (2 x 256 x 4 bytes) and 12 bytes of state |
| Stack room left | 12,168 (12,348) | 16,384 - 2,156 - 2,060; the linker requires at least 512 |

The disassembly (`build/fw/lanesim_fw.dis`) has no `mul`, `div`, `rem` or `call` to a library.

## Build

```bash
make fw        # in the main directory: build/fw/lanesim_fw.hex, one 32-bit word per line from address 0
```

RV32I, `-march=rv32i -mabi=ilp32 -ffreestanding -nostdlib`, no libgcc: the code has no `*`, `/` or
`%` on variables. The link fails if the program, its data and 512 bytes of stack do not fit
`RAM_WORDS` = 4,096 words.

## Limits

- **256 input rows and 256 output rows.** A design with more needs larger arrays (`LS_MAX_IN`,
  `LS_MAX_OUT`) or a map read again from the stream.
- **Inputs are random, one bit per lane, about half 1.** No other distribution yet.
- **An image is for one tile count and one `AW`.** Its sizes word must have the machine's tile
  count and `AW`, and depths at most the machine's
  ([compiler](../components/compiler/README.md#limits)); any other image ends with code 1, detail 2
  before its first `LOAD`. An image compiled with a smaller `--tile-instr` or `--xchg-depth` runs;
  one compiled for another tile count does not, even if its tiles would fit.
- **No timeout.** A stream that stops, or a hostlink that never answers, stops the firmware.

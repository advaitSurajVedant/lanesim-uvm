# fw: the firmware of lanesim

**The C program the [cpu](../components/cpu/README.md) runs in [`lanesim`](../rtl/README.md#lanesim):
it takes the compiled design from the input stream, loads it into the tiles, runs a number of
steps with random inputs and reports on the status pins.**

This is top-level code, not a component. One firmware serves every design: the design is not
linked in, it arrives in the stream. What any program for this CPU needs (the start code, the
linker script, the register addresses) is the cpu's, in
[`components/cpu/sw/`](../components/cpu/README.md#software).

**State: built (`make fw`); runs in the machine's tests of [`src/uvm/`](../uvm/README.md), which judge `lanesim` against the design's RTL in Verilator (stage 2, 2026-12-06).**

## What it does

| # | Step | Reads from the stream | Sends to the hostlink |
|---:|---|---|---|
| 1 | **Load** the image, word by word, as it arrives | Every word of the [image](../components/compiler/README.md#the-image) | For each tile: `LOAD_PROG` of every instruction, then `LOAD_FF_BASE`. `LOAD_XCHG` of every entry, then `LOAD_XCHG_LEN`. `WRITE` of every starting row, all 0 or all 1. The order of `system_controller.do_load` |
| 2 | **Keep the map**: the input rows and output rows go into two arrays in RAM | The image's input and output rows | |
| 3 | **Check** the image's last word, the sum | The sum | |
| 4 | Take the **plan** | 3 words: `seed`, `steps`, `run_max` | |
| 5 | **Steps**, `steps` times | | `WRITE` of every input row; one `RUN` of N; `READ` of every output row |
| 6 | **Report** on `done`, `pass`, `fail`, `value` | | |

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
CPU's external bus; its registers are the [hostlink's](../components/hostlink/README.md#registers).

| Function | Does | Bus transfers |
|---|---|---|
| `ls_load(kind, tile, addr, w0, w1, w2)` | `LOAD` one word of the design: kind, tile, address, the word as bits 31:0, 63:32, 74:64 | 3 stores |
| `ls_write(tile, field, lo, hi)` | `WRITE` a row | 3 stores |
| `ls_run(n)` | `RUN` n simulated cycles | 2 stores |
| `ls_read(tile, field)` | `READ` a row | 1 store |
| `ls_take(&lo)` | Take the oldest result: returns bits 63:32, puts 31:0 in `lo` | 2 loads |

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
| 1 | The image is not valid | 1 first word, 2 tiles (0 or above 16), 3 instructions of a tile (above 1,024), 4 exchange entries (above 1,024), 5 starting rows (above 16,384), 6 input rows (above `LS_MAX_IN`, or the first row has `first` = 0), 7 output rows (above `LS_MAX_OUT`), 8 the sum | Use of LaneSim |
| 2 | The plan is not valid | 2 `steps` is 0 or above 2^28 - 1; 3 `run_max` is not a power of two | Use of LaneSim |
| 3 | A `RUN` came back with `error` = 1 or a wrong `cycles` | The step, from 1 | 1: LaneSim, or the image it was given |
| 4 | A check of the design fired: a `fail*` output row was not 0 | The step, from 1 | 2: the design |

Codes 1 and 2 end the run before any `RUN`. The sum check comes after the image's last load,
before the plan.

## Sizes

Measured with `make fw` (riscv64-unknown-elf-gcc 13.2, `-O2`), from `size build/fw/lanesim_fw.elf`.

| Section | Bytes | What |
|---|---:|---|
| text | 1,976 | Code and constants |
| data | 0 | None: a reset needs no reload |
| bss | 2,060 | The two row arrays (2 x 256 x 4 bytes) and 12 bytes of state |
| Stack room left | 12,348 | 16,384 - 1,976 - 2,060; the linker requires at least 512 |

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
- **An image is for one tile count.** The image must be compiled with `--tiles` equal to the
  machine's `TILES` ([compiler](../components/compiler/README.md#limits)). The firmware does not
  compare the image's tile count with the machine's: it has no way to read `TILES`. On fewer
  tiles than the image has, the `LOAD`s to the missing tiles set the cluster's `error`; on more, a
  tile not loaded since power-on runs to the end of its program memory and sets `error`. Either
  way the first `RUN` comes back with `error` = 1: code 3, step 1. A reset does not clear a
  program memory, so a tile that still holds a program from an earlier image runs it again, with
  its first flip-flop row back at 0, and sets no `error`. The new image's exchange table does not
  name that tile, so the image's own tiles are not disturbed. Measured once on 2026-12-06, with a
  sequence that is not one of the tests: the `acc2` image streamed after the `acc3` image on 3
  tiles ended with `pass` and the `value` it gives on 2 tiles, and `tile_sva` reported the old
  program's writes (64 errors). So whether an image for fewer tiles runs depends on what the
  machine ran before: do not rely on it.
- **No timeout.** A stream that stops, or a hostlink that never answers, stops the firmware.

# cpu

**A small RISC-V computer that will run the controller's program: a CPU core, its RAM, an
address decode, an input stream port and pass/fail pins.**

**The CPU core is not this repository's work.** It is PicoRV32 by Claire Xenia Wolf (YosysHQ),
copied unmodified into [`vendor/picorv32/`](vendor/picorv32/README.md) under its ISC license and
verified upstream. This repository's own work in `src/components/cpu/` is everything around the core: the wrapper
RTL in `rtl/` (RAM, address decode, status registers, input stream), the testbench in `uvm/` and these pages.

**State: RTL and a UVM testbench against a model of the memory map. Synthesized, and placed and
routed by an open tool as an estimate; not run on a board.** What will be tested, and how, is in
[uvm/README.md](uvm/README.md).

## Why

The system needs a controller that loads a compiled design through the
[hostlink](../hostlink/README.md), runs it, checks the outputs and says pass or fail. A program on
a CPU does that more flexibly than a fixed state machine. A small core that is verified upstream
keeps this component's own work to the wrapper and its tests.

## Interface

![The cpu: the vendored core, the address decode, the RAM, the status registers and the input stream](docs/img/blocks.svg)

| Port | Dir | Bits | Meaning |
|---|---|---:|---|
| `clk` | in | 1 | The host clock. The whole component runs on it |
| `rst_n` | in | 1 | Reset, active low. Released in step with `clk`; the top level provides that |
| `bus_valid` | out | 1 | An external transfer is asked for. Held with `bus_addr`, `bus_wdata`, `bus_wstrb` until `bus_ready` |
| `bus_ready` | in | 1 | The transfer ends in this clock |
| `bus_addr` | out | 32 | Full address. Bits 1:0 are always 0 |
| `bus_wdata` | out | 32 | Write data |
| `bus_wstrb` | out | 4 | Byte enables. 0 means a read |
| `bus_rdata` | in | 32 | Read data, used only in the clock of `bus_ready` |
| `done`, `pass`, `fail` | out | 1 each | Bits 0, 1, 2 of the status register, set by the program |
| `value` | out | 32 | The value register, set by the program (for example a cycle count) |
| `fault` | out | 1 | Sticky until reset: the core trapped, or the program touched an unmapped address |
| `in_valid` | in | 1 | A word of the input stream is offered |
| `in_ready` | out | 1 | The word is taken on a clock where `in_valid` and `in_ready` are both high |
| `in_data` | in | 32 | The word. Held while `in_valid` is high and `in_ready` low |

| Parameter | Default | Meaning |
|---|---:|---|
| `RAM_WORDS` | 4,096 | RAM size in 32-bit words (16 KB), a power of two |
| `RAM_INIT` | `""` | A `$readmemh` file for the RAM: one 32-bit word per line from address 0. Empty: none |
| `BUGS` | 0 | One bit per planted bug (`cpu_pkg`). Only testbenches change it. See [uvm/README.md](uvm/README.md) |
| Core timing options | see [Decisions](#decisions) | Passed to the core. Only measurements change them |

### Memory map

| Address | What | Read | Write |
|---|---|---|---|
| `0x0000_0000` to `4 * RAM_WORDS - 1` | RAM: program, data, stack | The word | The bytes enabled |
| `0x4000_0000` | Status register | `{29'b0, fail, pass, done}` | A store that enables byte 0 sets `done`, `pass`, `fail` from bits 0, 1, 2. Other bytes are ignored |
| `0x4000_0004` | Value register | `value` | The bytes enabled |
| `0x4000_0008` | `IN_DATA` | The next word of the input stream. The load waits until a word is offered, and takes it | Ignored |
| `0x4000_000C` | `IN_STATUS` | Bit 0: a word is offered (`in_valid`). Bits 31:1: 0. Takes nothing | Ignored |
| `0x8000_0000` to `0xFFFF_FFFF` | External bus | One transfer on the bus | One transfer on the bus |
| Anything else | Unmapped | 0, and `fault` is set | Nothing is written, and `fault` is set |

A write to `IN_DATA` or `IN_STATUS`, of any width, is answered at once, changes nothing and does
not set `fault`.

The core starts at address 0 after reset, with its stack pointer at the top of the RAM
(`4 * RAM_WORDS`). Instruction fetches and data accesses use the same map. A fetch from the
external bus is a normal external read.

### Transfers

The core asks for one transfer at a time. Every address it gives is a word address (bits 1:0 are
0). A byte or half-word access enables its bytes, so `wstrb` is one of `0000` (read), `1111`,
`0011`, `1100`, `0001`, `0010`, `0100`, `1000`.

| Region | When the core gets its answer |
|---|---|
| RAM, status, value, `IN_STATUS`, unmapped; any write to `IN_DATA` | In the clock of the request. No wait |
| External bus | In the clock of `bus_ready`. `bus_valid` rises in the clock of the request, so a bus that answers at once costs no wait |
| Read of `IN_DATA` | In the clock of `in_valid`. `in_ready` rises in the clock of the request, so a word already offered costs no wait |

On the external bus:

| # | Rule |
|---|---|
| 1 | `bus_valid`, `bus_addr`, `bus_wdata` and `bus_wstrb` hold until the clock with `bus_ready` high. The transfer ends in that clock |
| 2 | Each request of the core for an external address makes exactly one transfer. No transfer for any other address |
| 3 | `bus_ready` while `bus_valid` is low is ignored |
| 4 | A bus that never answers stops the core. There is no timeout |

### Input stream

The input stream brings the compiled design to the tiles through the CPU without ever storing it
in the CPU's memory, so the RAM's 16 KB does not limit the size of a design. The component does
not know what the words mean: it hands each one to the program, in order, once.

The source is outside the component: a testbench now, a PC or a flash chip later. It runs on
`clk`.

| # | Rule |
|---|---|
| 1 | One word is taken per read of `IN_DATA`, on the clock edge that ends the read, however long it waited. No other access takes a word |
| 2 | `in_ready` is high in every clock of a read of `IN_DATA` and in no other clock. It is low while `rst_n` is low |
| 3 | A read of `IN_DATA` with no word offered waits. There is no timeout: with no word it waits forever, as on the external bus |
| 4 | The core's reads are whole words on its bus. So a byte or half-word load of `IN_DATA` also takes a whole word; the core keeps the bytes it asked for, the rest are lost. An instruction fetch from `IN_DATA` is a read and takes a word too |
| 5 | `IN_STATUS` shows `in_valid` as it is in the clock of the read. It takes nothing |
| 6 | There is no end marker. The program knows the length from the data |

A program reads a word with one `lw` from `IN_DATA`, which waits for it. It may also poll
`IN_STATUS` first and do other work while no word is offered.

### Reset

`rst_n` low clears `done`, `pass`, `fail`, `value` and `fault` at once, and holds `bus_valid` and
`in_ready` low, also before the next clock edge. A transfer waiting on the bus is dropped: the bus
side must forget it. A read of `IN_DATA` that waits is dropped and takes nothing: the word stays
offered, and the source keeps it for the next read. Nothing is written while `rst_n` is low. The RAM keeps its contents: a reset does not
reload the program. On the first clock with `rst_n` high the core starts again at address 0.

### Faults

`fault` goes high in the clock after its cause and stays high until reset.

| Cause | What the core does next |
|---|---|
| An access to an unmapped address, read or write | Goes on. A read returns 0 |
| The core traps: an illegal instruction, `ECALL`, `EBREAK`, a misaligned load, store or jump target | Stops. No more transfers until reset |

## Inside

| Module | Job |
|---|---|
| `picorv32` | The core, in [`vendor/picorv32/`](vendor/picorv32/README.md). Not this repository's work |
| `cpu_pkg` | The memory map, the regions, the planted bugs |
| `cpu_map` | The address decode: the RAM's ports, the status register strobes, the external bus, `in_ready`, the answer and the read data to the core |
| `cpu_ram` | `RAM_WORDS` words with byte enables and a synchronous read, written so FPGA tools infer block RAM |
| `cpu_regs` | The status, value and fault registers, with asynchronous reset |
| `cpu` | The core and the three blocks. No logic of its own |

A block RAM reads on a clock edge, so a read address taken from the request would cost a clock
per access. The core also gives the address of its next read one clock early, on its look-ahead
interface. `cpu_map` starts the RAM's read with it, so the word is there in the clock of the
request. Writes go in the clock of the request. The core's outputs are registers, and the bus
signals are those registers through the decode. There is no register between the core and the
bus, so the bus costs no clock of its own. The input stream is decoded the same way: `in_ready`
is the core's request through the decode, and `in_valid` and `in_data` go to the core's answer
and read data. See [Decisions](#decisions).

## Software

`sw/` holds what any program for this CPU needs. The test programs in `uvm/prog/` and the
[firmware](../../fw/README.md) of `lanesim` are built with it.

| File | What it is |
|---|---|
| `sw/cpu_start.S` | The start code at address 0: clears `.bss`, calls `main`, writes `done` with `pass` if `main` returns 0, else `done` with `fail`, then waits in a loop |
| `sw/cpu_link.ld` | The linker script: everything in the RAM from address 0, sized for `RAM_WORDS` = 4,096. The link fails if less than 512 bytes are left for the stack |
| `sw/cpu.h` | The register addresses of the memory map: `STATUS`, `VALUE`, `IN_DATA`, `IN_STATUS`, `EXT_BASE` |

`riscv64-unknown-elf-gcc` with `-march=rv32i -mabi=ilp32 -ffreestanding -nostdlib -nostartfiles`.
The RAM is not reloaded by a reset, so a program must not rely on `.data` it changed before.

## Numbers

Size and clock speed measured on 2026-12-06 with the defaults (`RAM_WORDS` = 4,096, the core
options in [Decisions](#decisions), no planted bug), with the input stream port.

| | Value | From |
|---|---|---|
| Size, AMD 7 series | 1,188 LUTs, 469 flip-flops, 12 LUTRAM (the core's registers), 4 `RAMB36` (the RAM) | `make synth` (Yosys `synth_xilinx`) |
| Size, Lattice ECP5 | 1,785 `LUT4`, 553 flip-flops, 32 `TRELLIS_DPR16X4` (registers), 8 `DP16KD` (the RAM) | `make fmax` (Yosys `synth_ecp5`) |
| Clock speed, placed and routed (estimate) | 97.7 MHz (seed 1), 99.1 MHz (seed 2); 99.4, 95.4 MHz with seeds 3, 4 | `make fmax`: nextpnr, ECP5-85, speed grade 8, no I/O pads. Seeds 3, 4: `SEEDS="3 4" make fmax` |
| Slowest path, seed 1 | The RAM's read data, through the read-data mux, into the core's load result register (`reg_out`): 10.24 ns | `make fmax` |
| Cost of the input stream port | +176 `LUT4` (1,609 without it), no flip-flop. Clock speed 95.4 to 99.4 MHz over seeds 1 to 4, against 102.4 to 106.8 MHz without it (about 6% lower) | The same commands on the tree before the port, 2026-12-06 |
| Simulation speed | About 72,000 clocks/s (`cpu_closure_test`: 1,924,994 clocks in 26.9 s, 2026-12-06) | `make regress`, Verilator 5, one thread |

The clock speed comes from nextpnr for a Lattice ECP5-85 (speed grade 8) with no I/O pads, so
paths to and from the ports are not counted. It is the tool's estimate, not a measurement on a
board.

Clocks per instruction, from the first clock of one instruction to the first clock of the next,
with every answer at once (RAM, status registers, `IN_DATA` with the words back to back, an
external bus with 0 waits). Measured in simulation on 2026-12-06 with `uvm/prog/cpu_perf.S` (32
instructions of one class per block, the cost of the block's marker subtracted), by `make perf`
(`cpu_perf_test`). The rows that existed before the input stream port gave the same clocks before
and after it. `make perf CORE_OPTS="-GBARREL_SHIFTER=0"` gave the core's default shifts, 5 clocks
by 1 and 14 by 31, as in the option table below (2026-12-05; not run again).

| Class | Clocks |
|---|---:|
| ALU, register and immediate or two registers (`addi`, `add`, `sltu`, `lui`, `auipc`) | 3 |
| Shift by 1 or by 31 | 3 |
| Branch not taken | 3 |
| Branch taken | 5 |
| `jal` | 3 |
| `jalr` | 6 |
| Load or store, any width, RAM, status register or external bus with 0 waits | 5 |
| External load or store with n waits | 5 + n |
| Load of `IN_DATA` with the word offered, any width; load of `IN_STATUS` | 5 |
| Load of `IN_DATA` from a source that leaves 8 clocks after each take | 8.88 (9 = 1 + 8 for every word but the first: the source sets the rate) |

## Run it

```bash
../../../tools/setup_tools.sh # once: Yosys, Verilator, UVM into ~/tools
make lint                 # Verilator lint of the RTL
make synth                # LUTs, flip-flops, block RAM (AMD 7 series)
make fmax                 # clock speed on a Lattice ECP5-85 (place and route)
make perf                 # clocks per instruction class, in simulation
make help                 # every target
```

`make lint` runs Verilator with `-Wall` on the component's own files. The vendored `picorv32.v` is
upstream's code and is never edited, so its warnings are switched off for that file only, by
`rtl/cpu_vendor.vlt`.

## Limits

- **No interrupts and no debug port.** The core is built without its interrupt support, and
  PicoRV32 has no debug port.
- **The core is no longer developed upstream.** Its README at the vendored commit says "This
  project is no longer under active development".
- **3 to 6 clocks per instruction.** PicoRV32 is built for size and clock speed, not for
  instructions per clock. See [Numbers](#numbers).
- **RV32I only.** No multiply or divide, no compressed instructions, no counters (`RDCYCLE`).
- **A bus that never answers stops the core.** See the bus rules.
- **A read of `IN_DATA` with no word offered stops the core.** See the stream rules. A program
  that must not wait polls `IN_STATUS` first.
- **The source of the stream runs on `clk`.** A source on another clock needs a clock crossing
  outside this component.
- **A misaligned store still writes before the trap.** The core asks for the store at the
  address rounded down to a word, with the byte enables of the misaligned access, one clock
  before it traps; the wrapper cannot tell it from an aligned store. Seen in `cpu_fault_test`:
  `sh` to an odd address wrote bytes 0 and 1 of the word, `sw` to an address 1 mod 4 wrote the
  whole word. A program must not rely on a misaligned store being stopped.

## Decisions

| Decision | Choice | Why |
|---|---|---|
| The core | PicoRV32, unmodified, vendored with its license | The owner's choice: small, ISC license, verified upstream with riscv-formal. Not written here |
| Instruction set | RV32I. No compressed, no multiply or divide, no interrupts, no counters, no co-processor port | The owner's choice. A controller program needs nothing more |
| Traps | On illegal instructions and misaligned accesses | A broken program shows as `fault` instead of running on |
| RAM | Block RAM, byte enables, synchronous read, the read started by the core's look-ahead interface | No wait clock per access |
| External bus | The core's request passed through, no register | No clock lost per external transfer |
| Core timing options | `BARREL_SHIFTER` = 1; `TWO_CYCLE_ALU`, `TWO_CYCLE_COMPARE` = 0; dual-port register file; `TWO_STAGE_SHIFT` = 1 (no effect with the barrel shifter) | Measured below: the most instructions per second, at 117 `LUT4` (8%) more than the core's defaults |
| `LATCHED_MEM_RDATA` | 0 | `bus_rdata` is valid only in the clock of `bus_ready`, so the core must latch it |
| Input stream: `in_ready` | Combinational: `in_ready` = `rst_n` and the core's request is a read of `IN_DATA`. No register in the stream's path | The core's request comes from registers and is held until the answer, like the bus. A register for `in_ready` or `in_data` would cost a clock per word or a buffer. With it a read of `IN_DATA` costs what a RAM load costs when a word is offered: 5 clocks, measured; a word that comes n clocks after the request adds n ([Numbers](#numbers)). The cost is about 6% of clock speed and 176 `LUT4` |

The input stream's choice creates these paths, all combinational inside `cpu_map`:

| From | Through | To |
|---|---|---|
| The core's `mem_valid`, `mem_addr`, `mem_wstrb` (registers) | decode | `in_ready` (port) |
| `in_valid` (port) | decode, answer | The core's `mem_ready` logic (registers in the core) |
| `in_valid` (port) | read mux (`IN_STATUS`) | The core's read data logic |
| `in_data` (port) | read mux (`IN_DATA`) | The core's read data logic (load result, instruction register) |

The paths from `in_valid` and `in_data` are the same kind as those from `bus_ready` and `bus_rdata`.
A source whose outputs are registers, and that reads `in_ready` into a register, adds one register
at each end. `make fmax` does not time paths from or to ports (no I/O pads), so these paths are not
in its number.

### The core's timing options, measured

2026-12-05, before the input stream port was added. Size and clock speed: `make fmax FMAX_ARGS="-G <option>=<value> ..."` (ECP5-85,
2 seeds, an estimate). Clocks per instruction: the scratch bench of [Numbers](#numbers). MIPS is
the lower clock speed of the two seeds divided by the mean clocks per instruction of an assumed
mix, not a measured program: 20% ALU with an immediate, 15% ALU with two registers, 5% shifts,
10% `lui`/`auipc`, 15% branches (half taken), 5% `jal`, 5% `jalr`, 15% loads, 10% stores.

| Options (changed from the core's defaults) | `LUT4` | Flip-flops | MHz, seeds 1, 2 | ALU | Shift by 1, 31 | Branch not taken, taken | `jalr` | Load, store | Mix | MIPS |
|---|---:|---:|---|---:|---|---|---:|---|---:|---:|
| None (`TWO_STAGE_SHIFT` = 1) | 1,492 | 560 | 106.5, 109.5 | 3 | 5, 14 | 3, 5 | 6 | 5, 5 | 4.12 | 25.8 |
| **`BARREL_SHIFTER` (chosen)** | **1,609** | **553** | **106.8, 102.4** | **3** | **3, 3** | **3, 5** | **6** | **5, 5** | **3.80** | **26.9** |
| `BARREL_SHIFTER`, `TWO_STAGE_SHIFT` = 0 | 1,699 | 553 | 105.6, 104.7 | 3 | 3, 3 | 3, 5 | 6 | 5, 5 | 3.80 | 27.5 |
| `TWO_STAGE_SHIFT` = 0 | 1,461 | 560 | 104.8, 103.3 | 3 | 5, 35 | 3, 5 | 6 | 5, 5 | 4.65 | 22.2 |
| `BARREL_SHIFTER`, `TWO_CYCLE_ALU` | 1,695 | 653 | 101.1, 108.6 | 4 | 4, 4 | 4, 6 | 7 | 5, 5 | 4.50 | 22.5 |
| `BARREL_SHIFTER`, `TWO_CYCLE_COMPARE` | 1,536 | 555 | 109.2, 105.4 | 3 | 3, 3 | 4, 6 | 6 | 5, 5 | 3.95 | 26.7 |
| `BARREL_SHIFTER`, both two-cycle options | 1,646 | 655 | 103.8, 103.1 | 4 | 4, 4 | 5, 7 | 7 | 5, 5 | 4.65 | 22.2 |
| Both two-cycle options | 1,619 | 598 | 103.4, 105.2 | 4 | 5, 14 | 5, 7 | 7 | 5, 5 | 4.92 | 21.0 |
| `BARREL_SHIFTER`, single-port register file | 1,620 | 544 | 97.2, 100.2 | 3 (4 with two registers) | 3, 3 | 4, 6 | 6 | 5, 6 | 4.20 | 23.1 |
| `BARREL_SHIFTER`, RAM read without the look-ahead interface (one wait per RAM read) | 1,736 | 470 | 107.4, 112.9 | 4 | 4, 4 | 4, 7 | 7 | 7, 6 | 5.03 | 21.4 |

What the table shows:

- **No option moves the clock speed beyond the spread between seeds** (97 to 113 MHz). In every
  configuration the slowest path starts at the RAM's read data and ends in the core (load data
  or instruction decode). The two-cycle options cut paths inside the core that are not the
  slowest, so they only add clocks.
- **The barrel shifter makes every shift 3 clocks** (5 to 14 without it) for 117 `LUT4` more.
  With it, `TWO_STAGE_SHIFT` = 0 changes nothing in the core's behaviour; it came out 90 `LUT4`
  larger in this run, so it stays at the core's default.
- **The single-port register file is not smaller on the ECP5** (1,620 `LUT4`) and costs a clock
  on instructions that read two registers.
- **The look-ahead read saves a clock per fetch and per load.** The read without it (a variant
  of `cpu_map` built for this measurement only) is not faster.

## Open decisions

| Decision | Options |
|---|---|
| Reset and the RAM | Keep the RAM as it is (now); or reload the program on reset, which needs a second copy of it |
| A bus that never answers | No timeout (now); or a timeout that ends the transfer and sets `fault` |
| A read of `IN_DATA` with no word | No timeout (now), as the bus |
| The program for the real system | A `RAM_INIT` file built by the firmware in the main directory (a later task) |

## Stages

- [x] 0. Specification
- [x] 1. RTL first pass, measurements of the core's options
- [x] 2. UVM skeleton, one passing test
- [x] 3. Memory-map model and scoreboard
- [x] 4. Tests and assertions
- [x] 5. Coverage closure, planted bugs caught
- [x] 6. Measurements written into this page
- [x] 7. Input stream port: specification, RTL, tests, planted bugs, measurements

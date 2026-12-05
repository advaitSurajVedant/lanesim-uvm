# cpu

**A small RISC-V computer that will run the controller's program: a CPU core, its RAM, an
address decode and pass/fail pins.**

**The CPU core is not this repository's work.** It is PicoRV32 by Claire Xenia Wolf (YosysHQ),
copied unmodified into [`vendor/picorv32/`](vendor/picorv32/README.md) under its ISC license and
verified upstream. This repository's own work in `cpu/` is everything around the core: the wrapper
RTL in `rtl/` (RAM, address decode, status registers), the testbench in `uvm/` and these pages.

**State: specification. Nothing built yet.** What will be tested, and how, is in
[uvm/README.md](uvm/README.md).

## Why

The system needs a controller that loads a compiled design through the
[hostlink](../hostlink/README.md), runs it, checks the outputs and says pass or fail. A program on
a CPU does that more flexibly than a fixed state machine. A small core that is verified upstream
keeps this part's own work to the wrapper and its tests.

## Interface

![The cpu: the vendored core, the address decode, the RAM and the status registers](docs/img/blocks.svg)

| Port | Dir | Bits | Meaning |
|---|---|---:|---|
| `clk` | in | 1 | The host clock. The whole part runs on it |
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
| `0x8000_0000` to `0xFFFF_FFFF` | External bus | One transfer on the bus | One transfer on the bus |
| Anything else | Unmapped | 0, and `fault` is set | Nothing is written, and `fault` is set |

The core starts at address 0 after reset, with its stack pointer at the top of the RAM
(`4 * RAM_WORDS`). Instruction fetches and data accesses use the same map. A fetch from the
external bus is a normal external read.

### Transfers

The core asks for one transfer at a time. Every address it gives is a word address (bits 1:0 are
0). A byte or half-word access enables its bytes, so `wstrb` is one of `0000` (read), `1111`,
`0011`, `1100`, `0001`, `0010`, `0100`, `1000`.

| Region | When the core gets its answer |
|---|---|
| RAM, status, value, unmapped | In the clock of the request. No wait |
| External bus | In the clock of `bus_ready`. `bus_valid` rises in the clock of the request, so a bus that answers at once costs no wait |

On the external bus:

| # | Rule |
|---|---|
| 1 | `bus_valid`, `bus_addr`, `bus_wdata` and `bus_wstrb` hold until the clock with `bus_ready` high. The transfer ends in that clock |
| 2 | Each request of the core for an external address makes exactly one transfer. No transfer for any other address |
| 3 | `bus_ready` while `bus_valid` is low is ignored |
| 4 | A bus that never answers stops the core. There is no timeout |

### Reset

`rst_n` low clears `done`, `pass`, `fail`, `value` and `fault` at once, and holds `bus_valid` low,
also before the next clock edge. A transfer waiting on the bus is dropped: the bus side must
forget it. Nothing is written while `rst_n` is low. The RAM keeps its contents: a reset does not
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
| `cpu_map` | The address decode: the RAM's ports, the status register strobes, the external bus, the answer and the read data to the core |
| `cpu_ram` | `RAM_WORDS` words with byte enables and a synchronous read, written so FPGA tools infer block RAM |
| `cpu_regs` | The status, value and fault registers, with asynchronous reset |
| `cpu` | The core and the three blocks. No logic of its own |

A block RAM reads on a clock edge, so a read address taken from the request would cost a clock
per access. The core also gives the address of its next read one clock early, on its look-ahead
interface. `cpu_map` starts the RAM's read with it, so the word is there in the clock of the
request. Writes go in the clock of the request. The core's outputs are registers, and the bus
signals are those registers through the decode. There is no register between the core and the
bus, so the bus costs no clock of its own.

## Numbers

Not measured yet. Size, clock speed and clocks per instruction come with the RTL (stage 1).

## Run it

```bash
make help
```

## Limits

- **No interrupts and no debug port.** The core is built without its interrupt support, and
  PicoRV32 has no debug port.
- **The core is no longer developed upstream.** Its README at the vendored commit says "This
  project is no longer under active development".
- **About 3 to 6 clocks per instruction.** PicoRV32 is built for size and clock speed, not for
  instructions per clock. Measured values come with the RTL.
- **RV32I only.** No multiply or divide, no compressed instructions, no counters (`RDCYCLE`).
- **A bus that never answers stops the core.** See the bus rules.

## Decisions

| Decision | Choice | Why |
|---|---|---|
| The core | PicoRV32, unmodified, vendored with its license | The owner's choice: small, ISC license, verified upstream with riscv-formal. Not written here |
| Instruction set | RV32I. No compressed, no multiply or divide, no interrupts, no counters, no co-processor port | The owner's choice. A controller program needs nothing more |
| Traps | On illegal instructions and misaligned accesses | A broken program shows as `fault` instead of running on |
| RAM | Block RAM, byte enables, synchronous read, the read started by the core's look-ahead interface | No wait clock per access |
| External bus | The core's request passed through, no register | No clock lost per external transfer |
| Core timing options | Measured in stage 1: clock speed, size, clocks per instruction | The aim is the most instructions per second at a reasonable size |

## Open decisions

| Decision | Options |
|---|---|
| Reset and the RAM | Keep the RAM as it is (now); or reload the program on reset, which needs a second copy of it |
| A bus that never answers | No timeout (now); or a timeout that ends the transfer and sets `fault` |
| The program for the real system | A `RAM_INIT` file built by the firmware in the main directory (a later task) |

## Stages

- [x] 0. Specification
- [ ] 1. RTL first pass, measurements of the core's options
- [ ] 2. UVM skeleton, one passing test
- [ ] 3. Memory-map model and scoreboard
- [ ] 4. Tests and assertions
- [ ] 5. Coverage closure, planted bugs caught
- [ ] 6. Measurements written into this page

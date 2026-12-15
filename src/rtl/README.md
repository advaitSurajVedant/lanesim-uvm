# system and lanesim

**The components wired together: `system_cluster` (the cluster and its tiles), `system` (the
hostlink and `system_cluster`) and `lanesim` (the whole machine: a CPU runs the firmware, which
streams a compiled design in and runs it on the tiles).**

This is the top-level RTL, not a component. Each component is tested on its own in its folder; the components
are tested together in the top-level `src/uvm/`.

| Module | What it wires | Ports |
|---|---|---|
| `system_cluster` | The [cluster](../components/cluster/README.md) and `TILES` [tiles](../components/tile/README.md) | The cluster's host side |
| `system` | The [hostlink](../components/hostlink/README.md) and `system_cluster` | The host's command and result ports, two clocks |
| `lanesim` | The [cpu](../components/cpu/README.md), the hostlink's [register front-end](../components/hostlink/README.md#register-front-end-hostlink_regs) `hostlink_regs` and `system` | The image stream, the status pins, two clocks |

**State: `system_cluster` and `system`: RTL and a UVM testbench at two levels, `system_cluster`
driven directly on the cluster's ports, and `system` with a controller that runs the accumulator
design through the hostlink, both compared with the design's own RTL. Placed and routed by an
open tool as an estimate; not run on a board. `lanesim`: RTL, lint clean, placed and routed as an estimate, simulated with the firmware and judged against the design's own RTL in Verilator (64 lanes), row by row, on the designs acc2, acc3, accbug2 and mac4.** What is tested,
and how, is in [uvm/README.md](../uvm/README.md).

## Why

The [hostlink](../components/hostlink/README.md) was verified against a model of the cluster, and the
[cluster](../components/cluster/README.md) with a host on its own ports. Neither showed that the two work
together on a real design, or what the host I/O costs then. And the cluster is tested alone,
with a responder in place of its tiles, so the cluster wired to real tiles needs its own tests.
Driven directly, `system_cluster` spends 39 clocks per simulated cycle on host I/O for the
accumulator split over 2 tiles. Through the hostlink it spends 22 ([Numbers](#numbers)).

`system` still needs a host that sends the hostlink's commands (93 bits at `AW` 10). `lanesim` puts the
[cpu](../components/cpu/README.md) there, so the whole machine runs from one stream of words and
reports on a few pins.

## lanesim

![lanesim: the image stream, the cpu, hostlink_regs, and system with the hostlink, the cluster and the tiles](../../docs/img/system_blocks.svg)

The CPU runs the [firmware](../fw/README.md) from its RAM. The firmware takes the compiled design,
the **image**, from the input stream word by word and passes each word on to the tiles through
`hostlink_regs` and the hostlink. It keeps none of it but the map of input and output rows, so
the CPU's 16 KB do not limit the size of the design. The image's format is the
[compiler's](../components/compiler/README.md#the-image); what the firmware does with it is in
[fw/README.md](../fw/README.md).

| Port | Dir | Bits | Clock | Meaning |
|---|---|---:|---|---|
| `host_clk` | in | 1 | | The CPU's clock, also the hostlink's host side |
| `cluster_clk` | in | 1 | | The cluster's clock |
| `rst_n` | in | 1 | | Reset of everything, active low, asynchronous. See [Reset](#reset) |
| `img_valid`, `img_ready`, `img_data` | in, out, in | 1, 1, 32 | host | The input stream: the image, then the plan. A word is taken on an edge where `img_valid` and `img_ready` are high. The cpu's [input stream](../components/cpu/README.md#input-stream) port, passed through |
| `done`, `pass`, `fail` | out | 1 each | host | The firmware's report. See [fw/README.md](../fw/README.md#reports) |
| `value` | out | 32 | host | The sum on `pass`, the code and detail on `fail` |
| `fault` | out | 1 | host | The cpu's `fault`: a trap or an unmapped access |

| Parameter | Default | Meaning |
|---|---:|---|
| `TILES` | 2 | Tiles in the cluster, 1 to 16 (2^`TW`). Checked at build time |
| `PROG_DEPTH` | 2^`AW` | Instructions per tile, 2 to 2^`LAW` (what the load address reaches; `LAW` = `AW`, 1,024 at `AW` 10). Checked at build time in `system_cluster`; a power of two, checked at build time here (`SIZES` holds its log2) |
| `XCHG_DEPTH` | 2^`AW` | Entries in the exchange table, 2 to 2^`AW` (1,024 at `AW` 10). Checked at build time in the [cluster](../components/cluster/README.md#interface); a power of two, checked at build time here |
| `DEPTH` | 16 | Words in each hostlink FIFO |
| `RAM_WORDS` | 4,096 | The CPU's RAM in 32-bit words (16 KB) |
| `RAM_INIT` | `""` | The firmware: a `$readmemh` file for the CPU's RAM. `""` for synthesis |
| `BUGS` | 0 | One bit per planted wiring bug (`system_pkg`), 10 bits. Bits 0 to 4 and 9 go down to `system`. Only testbenches change it |

| Block | Module | Clock | Does |
|---|---|---|---|
| `u_host_rst` | `hostlink_reset` | host | Releases `rst_n` in step with `host_clk`, for the CPU and `hostlink_regs` |
| `u_cpu` | `cpu` | host | Runs the firmware. Its external bus goes to `u_regs`; its input stream port is `img_*` |
| `u_regs` | `hostlink_regs` | host | Turns the CPU's 32-bit loads and stores into the hostlink's commands (93 bits at `AW` 10) and 64-bit results; returns `SIZES` |
| `u_system` | `system` | host, cluster | The hostlink, the cluster and the tiles. Gets the raw `rst_n`; it has its own `hostlink_reset` copies |
| `lanesim` | | | Wires only, and the planted bugs |

**The CPU's bus.** Every address from `0x8000_0000` up is the CPU's external bus, and all of it
goes to `hostlink_regs`, which decodes only `bus_addr[4:2]`. So its 8 registers repeat every
32 bytes; the firmware uses `0x8000_0000` to `0x8000_001C` (not `STATUS`). `hostlink_regs` keeps `BUG` = 0 and
the cpu its own `BUGS` = 0: `lanesim`'s planted bugs are in its wiring only.

**`SIZES`.** `lanesim` sets `hostlink_regs`' parameter `SIZES` to `system_pkg::sizes_word(TILES,
tile_pkg::AW, PROG_DEPTH, XCHG_DEPTH)`: the machine's sizes in this layout, which the compiler
also writes as an image's [sizes word](../components/compiler/README.md#the-image). The
[firmware](../fw/README.md#what-it-does) reads it at `0x8000_001C`.

| Bits | Field | 2 tiles, `AW` 10 | `AW` 11 | `AW` 12 |
|---|---|---:|---:|---:|
| 10:0 | `TILES` | 2 | 2 | 2 |
| 15:12 | `tile_pkg::AW`, row address bits | 10 | 11 | 12 |
| 20:16 | log2 of `PROG_DEPTH` (default 2^`AW`) | 10 | 11 | 12 |
| 28:24 | log2 of `XCHG_DEPTH` (default 2^`AW`) | 10 | 11 | 12 |
| Other | 0 | | | |
| The word | | `0x0A0A_A002` | `0x0B0B_B002` | `0x0C0C_C002` |

The default machine reads `0x0A0A_A002`. The field positions are constants of `system_pkg`
(`SZ_*`). The register holds a log2, so `lanesim` stops the build when `PROG_DEPTH` or
`XCHG_DEPTH` is not a power of two (`make size-checks` tries both).

**No register on the bus.** The cpu passes its core's request to the bus without a register, and
`hostlink_regs` answers combinationally from its FIFOs' flags. So a path runs from the core's
registers through the cpu's decode and `hostlink_regs`' decode into the command FIFO, and from the
FIFOs' flags back into the core. Both clocks of these paths are `host_clk`, so `make fmax` times
them.

**The input stream is not timed.** `img_ready` is combinational from the core's request, and
`img_valid` and `img_data` go combinationally into the core (the cpu's
[decision](../components/cpu/README.md#decisions)). A source should drive `img_valid` and `img_data`
from registers and take `img_ready` into a register. `make fmax-lanesim` has no I/O pads, so it does
not time paths through `img_*`.


## system: interface

`lanesim`'s figure [above](#lanesim) shows `system` inside it.

| Signal | Direction | Bits | Meaning |
|---|---|---:|---|
| `host_clk` | in | 1 | The host's clock |
| `cluster_clk` | in | 1 | The cluster's clock |
| `rst_n` | in | 1 | Reset of both, active low, asynchronous. See [Reset](#reset) |
| `cmd_valid`, `cmd_ready` | in, out | 1, 1 | A command is taken on a `host_clk` edge where both are high |
| `cmd` | in | 93 | The command: `WRITE`, `RUN`, `READ`, `LOAD`, as the [hostlink](../components/hostlink/README.md#commands) defines them. 93 bits at `AW` 10, 99 at 11, 105 at 12 |
| `rsp_valid`, `rsp_ready` | out, in | 1, 1 | A result is taken on a `host_clk` edge where both are high |
| `rsp` | out | 64 | The result: a row for a `READ`, `{31'b0, error, cycles}` for a `RUN` |

Everything else is the hostlink's and the cluster's. The top level owns only the wiring.

| Parameter | Default | Meaning |
|---|---:|---|
| `TILES` | 2 | Tiles in the cluster, 1 to 16 (2^`TW`). Checked at build time |
| `PROG_DEPTH` | 2^`AW` | Instructions per tile, 2 to 2^`LAW` (what the load address reaches; 1,024 at `AW` 10). Checked at build time in `system_cluster` |
| `XCHG_DEPTH` | 2^`AW` | Entries in the exchange table, 2 to 2^`AW` (1,024 at `AW` 10). Checked at build time in the [cluster](../components/cluster/README.md#interface) |
| `DEPTH` | 16 | Words in each hostlink FIFO |
| `BUGS` | 0 | One bit per planted wiring bug (`system_pkg`). Only testbenches change it |

The hostlink's `ROW_LAT` is set from the cluster's `cluster_pkg::HOST_RD_LAT` (5), so the two
cannot disagree. The cluster's `LANES` is set from `hostlink_pkg::ROW_W` (64), for the same reason.

The hostlink takes its widths from its own package. `system` stops the build when they differ
from the others':

| `hostlink_pkg` | Must equal | `AW` 10 | `AW` 11 | `AW` 12 |
|---|---|---:|---:|---:|
| `TILE_W` | `cluster_pkg::TW`, tile number bits | 4 | 4 | 4 |
| `ROWF_W` | `tile_pkg::RW`, row field bits | 11 | 12 | 13 |
| `LADDR_W` | `cluster_pkg::LAW`, load address bits | 10 | 11 | 12 |
| `DATA_W` | `cluster_pkg::LW`, load word bits | 75 | 80 | 85 |
| `KIND_W` | `$bits(cluster_pkg::load_sel_e)`, load kind bits | 2 | 2 | 2 |

`hostlink_pkg::ROW_AW` and `tile_pkg::AW` both take the build's macro `LANESIM_AW`, so the
widths that follow `AW` agree at every `AW` the tile allows (10 to 12).

These checks cannot be tried without editing a package, so `make size-checks` does not try them.
It tries the others with the numbers of the build's `AW` (a depth of 2^(`AW` + 1) where 2^`AW`
is the largest), and the tile's own range: `LANESIM_AW` 9 and 13 must stop the build with
"tile: AW = 9; it must be 10 to 12" and "tile: AW = 13; it must be 10 to 12".

A failed check stops lint, synthesis and every testbench build (Verilator with
`-Werror-USERFATAL`).

## system: inside

| Module | Clock | Job |
|---|---|---|
| `system_pkg` | | The planted bugs of `lanesim`, `system` and `system_cluster`; the layout of `SIZES` (`sizes_word`) |
| `hostlink` | Both | Commands in, results out. Drives the cluster's load port, row port and `start` |
| `hostlink_reset` | Cluster | A second copy: releases `rst_n` in step with `cluster_clk` for the cluster |
| `system_cluster` | Cluster | The cluster and `TILES` tiles, below |
| `system` | Both | Wires only. The signals between the hostlink and the cluster carry the cluster's port names |

## system_cluster

![system_cluster: the cluster and its tiles](../../docs/img/system_cluster.svg)

Its ports are the cluster's [host side](../components/cluster/README.md#interface), one clock. Everything
inside is wiring: each port of the cluster's [tile side](../components/cluster/README.md#interface) goes to
the [tile port](../components/tile/README.md#interface) of the same name without `tile_`.

| Parameter | Default | Meaning |
|---|---:|---|
| `TILES` | 2 | Tiles, 1 to 16 (2^`TW`). Checked at build time |
| `XCHG_DEPTH` | 2^`AW` | Entries in the exchange table, 2 to 2^`AW` (1,024 at `AW` 10). Checked at build time in the [cluster](../components/cluster/README.md#interface) |
| `LANES` | 64 | Bits per row |
| `PROG_DEPTH` | 2^`AW` | Instructions per tile, 2 to 2^`LAW` (what the load address reaches; 1,024 at `AW` 10). Checked at build time in `system_cluster` |
| `BUGS` | 0 | One bit per planted wiring bug (`system_pkg`). `system` passes its own down |

| Module | Job |
|---|---|
| `cluster` | Control and exchange: starts the tiles, waits for all, copies rows, the host side |
| `tile` | `TILES` copies, `g_tile[k].u_tile` |
| `system_cluster` | Wires only |

**The wiring between the cluster and the tiles**

| Cluster port | Tile port | To |
|---|---|---|
| `tile_start` | `start` | every tile |
| `tile_prog_we[k]` | `prog_we` | tile k |
| `tile_prog_addr` | `prog_addr` | every tile, the low log2(`PROG_DEPTH`) bits |
| `tile_prog_wdata` | `prog_wdata` | every tile |
| `tile_cfg_ff_base[k]` | `cfg_ff_base` | tile k |
| `tile_row_we[k]`, `tile_row_re[k]`, `tile_row_addr[k]` | `row_we`, `row_re`, `row_addr` | tile k |
| `tile_row_wdata` | `row_wdata` | every tile |
| `tile_row_rdata[k]` | `row_rdata` | from tile k |
| `tile_done[k]`, `tile_error[k]` | `done`, `error` | from tile k |
| | `busy`, `row_rvalid`, `cycles` | not connected; `system_cluster_sva` reads `busy` and `row_rvalid` |

## Reset

**lanesim.** One input, `rst_n`, resets everything. `u_host_rst` releases it in step with
`host_clk` for the CPU and `hostlink_regs`; `system` gets the raw `rst_n` and releases it with its
own copies, as below. So two copies of `hostlink_reset` run on `host_clk`: `u_host_rst` and the
hostlink's host-side one. On hardware they can release one clock apart. This is harmless:
`hostlink_regs` answers no transfer while its reset is low and in the first clock after it
(`bus_ready`, `cmd_valid` and `rsp_ready` stay low), and the hostlink's `cmd_ready` and `rsp_valid`
are low until its own host side is out of reset, so a transfer asked for then waits. And the
firmware's first bus access comes after its start code and its first read of the stream, many
clocks after the reset. The simulation releases both on the same edge, so this is reasoning, not a
test result. `img_ready` is low while the CPU is in reset (the cpu's rule): no word is taken in
reset.

A reset restarts the firmware at address 0. The RAM is not reloaded. The stream must start again
from the image's first word ([fw/README.md](../fw/README.md#reset)).

**system.** One input, `rst_n`, resets the hostlink and the cluster. The hostlink releases it on each side
through its own `hostlink_reset`. The cluster gets a third copy, released in step with
`cluster_clk`, so the cluster never leaves reset between two clock edges (assertion
`a_reset_on_edge`).

On hardware the two copies on `cluster_clk`, the hostlink's own and the cluster's, can release
one clock apart. This is harmless. The hostlink issues nothing for `ROW_LAT` + 1 = 6 clocks after
its reset (the `boot` counter in `hostlink_exec`), and its outputs `load_we`, `row_we`, `row_re`
and `start` are low in reset. The simulation releases both on the same edge, so this is
reasoning, not a test result.

After a reset in traffic every queued command and result is gone, a `RUN` stops, and the
cluster's `error`, `cycles`, table length and first flip-flop rows are 0. The cluster's
memories keep their contents. A host must load the design again (the table length and the
first flip-flop rows are lost), and the design's flip-flop rows hold whatever the last run left.
The testbench then runs 2 simulated cycles with the design's own reset input high in every lane.

## Planted wiring bugs

`BUGS` is 10 bits (`BUG_*` in [`system_pkg.sv`](system_pkg.sv)). With `BUGS` = 0 every signal is
a plain wire. Only testbenches change it. `lanesim` passes its `BUGS` down to `system`, and
`system` to `system_cluster`; each uses only its own bits.

| Bit | In | Planted problem |
|---:|---|---|
| 0 | `system` | `row_tile[1]` and `row_tile[0]` swapped on the way to the cluster |
| 1 | `system` | `load_sel[1]` tied low on the way to the cluster |
| 2 | `system` | The hostlink's `done` taken from the cluster's `busy` |
| 3 | `system_cluster` | The row read data of tiles 0 and 1 swapped on the way to the cluster (2 tiles or more) |
| 4 | `system_cluster` | Every tile gets tile 0's first flip-flop row |
| 5 | `lanesim` | The CPU's `bus_ready` tied high (`BUG_READY_HIGH`) |
| 6 | `lanesim` | `bus_addr[4]` tied low on the way to `hostlink_regs` (`BUG_ADDR4_LOW`) |
| 7 | `lanesim` | The CPU's `in_valid` tied high (`BUG_IMG_VALID_HIGH`) |
| 8 | `lanesim` | The `pass` and `fail` pins swapped (`BUG_PASS_FAIL`) |
| 9 | `system_cluster` | Tile 0's `error` tied low on the way to the cluster (`BUG_ERROR_LOW`): the host never hears of it |

## Numbers

**lanesim**, 2 tiles, no planted bug. The clock speeds, the slowest path and the ECP5 cells in
this table were measured on 2026-12-06, before any step of the sizes proposal. They are not the
current ones: those are in the `AW` 10 row of the clock table below, measured on 2026-12-09
(158.2 to 158.8 MHz `cluster_clk`, 90.0 to 92.8 MHz `host_clk`, 8,374 LUT4). The other rows
give their dates. The clock speeds are estimates: placed and routed, no timing constraints
between the clocks.

| | Value | From |
|---|---:|---|
| Clock speed, `cluster_clk` | 160.4 to 162.9 MHz (2026-12-06) | `make fmax-lanesim`, seeds 1 and 2 |
| Clock speed, `host_clk` | 87.8 to 92.5 MHz (2026-12-06) | `make fmax-lanesim`, seeds 1 and 2 |
| Slowest path, `host_clk`, seed 1, 2026-12-06 | 11.39 ns (3.08 ns logic, 8.31 ns routing): the core's `mem_valid`, the cpu's address decode (`cpu_map`), `hostlink_regs`' ready from its result FIFO, the core's `mem_xfer`, its state, into `mem_wordsize`. It goes through the bus: 5.2 ns of it before the core's `mem_xfer` | `make fmax-lanesim` (nextpnr report) |
| Cells, Lattice ECP5, 2026-12-06 | 8,243 LUT4, 5,411 flip-flops, 36 block RAMs (DP16KD), 88 LUT RAMs (DPR16X4) | `make fmax-lanesim` (Yosys `synth_ecp5`) |
| Cells, AMD 7-series | 4,608 LUTs, 4,438 flip-flops, 50 LUT RAMs, 13 RAMB36, 10 RAMB18, 85 SRLs (2026-12-09; `main` the same day: 4,591 LUTs, the rest the same) | `make synth` (Yosys `synth_xilinx`) |
| Longest path between registers | 38 gates, into the core's `mem_wordsize`; the cpu's RAM and the tiles' RAMs as stubs (2026-12-06) | `make depth-lanesim` |
| Simulation, `ls_smoke_test` (239-word image of `acc2`, 8 steps of 1 cycle) | 50,344 host clocks from reset to `done` (2026-12-09) | `make ls-sim`, seed 1 |
| Cluster clocks per simulated cycle, the cpu as the controller, `RUN` of 1 per step, host and cluster clock 10 ns | `acc2` 3,430.00, `acc3` 3,438.00, `mac4` 19,804.00 (2026-12-09) | `make perf` (`ls_perf_test`) |
| Same, inside one `RUN` of 100 | `acc2` 53.99, `acc3` 61.99, `mac4` 500.99 (2026-12-09) | `make perf` (`ls_perf_test`) |

**lanesim at another `AW`**, 2 tiles, default depths (2^`AW`), no planted bug. `make synth` and
`make synth AW=<n>` (Yosys `synth_xilinx`, AMD 7-series), 2026-12-09. `AW` 10 is the row above,
the same before and after the `AW` work.

| `AW` | Rows per tile | LUTs | Flip-flops | LUT RAMs | RAMB36 | RAMB18 | SRLs |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 10 | 1,024 | 4,608 | 4,438 | 50 | 13 | 10 | 85 |
| 11 | 2,048 | 5,160 | 4,659 | 51 | 14 | 18 | 88 |
| 12 | 4,096 | 5,468 | 4,815 | 52 | 44 | 0 | 91 |

Placed and routed (estimate), Lattice ECP5-85, `make fmax-lanesim` and `make fmax-lanesim AW=<n>`,
seeds 1 and 2, 2026-12-09, after the `AW` work. These are the current clock speeds and ECP5
cells of `lanesim`. Those in the table at the top of this section are of 2026-12-06.

| `AW` | `cluster_clk` | `host_clk` | Slowest path, seed 1 | Cells (Yosys `synth_ecp5`) |
|---:|---:|---:|---|---|
| 10 | 158.18 to 158.78 MHz | 90.03 to 92.84 MHz | `host_clk`, 11.11 ns: the cpu's RAM into the core's `reg_out` | 8,374 LUT4, 5,411 flip-flops, 36 DP16KD, 88 DPR16X4 |
| 11 | 147.32 to 150.31 MHz | 88.62 to 94.87 MHz | `host_clk`, 10.54 ns: a reset flip-flop into the core's `decoder_trigger` | 9,542 LUT4, 5,668 flip-flops, 46 DP16KD, 89 DPR16X4 |
| 12 | 111.98 to 119.63 MHz | 84.08 to 88.40 MHz | `host_clk`, 11.89 ns: the cpu's RAM into the core's branch decode | 9,895 LUT4, 5,862 flip-flops, 88 DP16KD, 91 DPR16X4 |

`host_clk` is 2.2 to 2.4 times slower in `lanesim` than in `system` (197 to 221 MHz): the cpu, not the
hostlink, sets it. The slowest path is the PicoRV32 core's own (vendored, unchanged) memory
handshake, with the bus ready of `hostlink_regs` in it.


Measured on 2026-12-05, the clock speeds, slowest paths and cell counts on 2026-12-06. No planted bug. `make` commands run in the main directory. The design
is the tile's accumulator, `acc_checked`, split over 2 tiles (`acc2`) and 3 tiles (`acc3`) by the
compiler.

**system_cluster**, driven directly on the cluster's host side.

| | Value | From |
|---|---:|---|
| Clocks per simulated cycle, `acc2` | 92: 53 running, 39 host I/O | `make perf` (`acc_random_test`) |
| Same, `acc3` | 100: 61 running, 39 host I/O | `make perf` |
| Clock speed, 2 tiles, placed and routed (estimate) | 152.5 to 156.4 MHz | `make fmax-system-cluster`, 2 seeds, 2026-12-06 |
| Slowest path, seed 1 | 6.39 ns: a bank block RAM output of tile 0 into its read register in `tile_read` | `make fmax-system-cluster` |
| Cells, 2 tiles | 6,404 LUT4, 4,336 flip-flops, 28 block RAMs (DP16KD) | `make fmax-system-cluster` (Yosys `synth_ecp5`) |
| Longest path between registers, 2 tiles | 10 gates | `make depth` |

Before the tiles left the cluster, the cluster with 2 tiles inside placed and routed at 157.3
and 160.2 MHz. `system_cluster`, the same logic, gave 153.8 and 161.9 MHz right after (both
2026-12-05): -2.3% and +1.1%, within the spread between seeds. The table's values are from
2026-12-06, after the cluster's error handling changed.

**system**, `DEPTH` = 16. Per simulated cycle the host sends 12 `WRITE`s, one `RUN` of 1 and 8 `READ`s on `acc2`.

| | Value | From |
|---|---:|---|
| Cluster clocks per simulated cycle, `acc2`, `RUN` of 1, host clock = cluster clock (10 ns) | 75.0: 53.0 running, 22.0 host I/O | `make perf` |
| Same, host clock 3x slower (30 ns) | 78.0: 53.0 running, 25.0 host I/O | `make perf` |
| Same, `acc3`, host clock 10 ns and 30 ns | 83.0 (61.0 + 22.0) and 87.0 (61.0 + 26.0) | `make perf` |
| `system_cluster` driven directly, for comparison | `acc2` 92 (53 + 39), `acc3` 100 (61 + 39) | `make perf` |
| Cluster clocks per simulated cycle inside one `RUN` of 100, inputs held | `acc2` 53.99, `acc3` 61.99, at both host clocks | `make perf` |
| Clock speed `cluster_clk`, 2 tiles, placed and routed (estimate) | 152.3 to 152.8 MHz | `make fmax-system`, 2 seeds, 2026-12-06 |
| Clock speed `host_clk`, same (estimate) | 197.4 to 220.6 MHz | `make fmax-system`, 2 seeds, 2026-12-06 |
| Slowest path (`cluster_clk`), seed 1 | 6.57 ns: a bank block RAM output of tile 1 into its read register in `tile_read` | `make fmax-system` |
| Cells, 2 tiles | 6,598 LUT4, 4,764 flip-flops, 28 block RAMs (DP16KD), 56 LUT RAMs | `make fmax-system` (Yosys `synth_ecp5`) |
| Time per simulated cycle at 152.3 MHz (estimate) | `acc2`: 492 ns with a `RUN` of 1, 354 ns inside a `RUN` of 100. `acc3`: 545 ns and 407 ns. `system_cluster` driven directly at its own 152.5 MHz: `acc2` 92 clocks = 603 ns, `acc3` 100 clocks = 656 ns | `make perf` x `make fmax` |
| Simulation speed of the testbench | About 11,000 to 16,000 cluster clocks per second | `make regress` logs |

The clock speed comes from nextpnr for a Lattice ECP5-85 (speed grade 8) with no I/O pads, so
paths to and from the ports are not counted. It is the tool's estimate, not a measurement on a
board. The `acc3` times use the clock speed of 2 tiles; 3 tiles were not placed and routed. Each
time uses the lower of 2 seeds.

The 22 clocks of host I/O on `acc2`: 12 `WRITE`s and 8 `READ`s go out one per clock, and
`done`, the executor leaving its `RUN` state and `start` take one each. Driven directly, the
`system_cluster` pays 39, because that host waits for each `READ`'s answer. Through the hostlink the
`READ`s are in flight together and the last answer is in before the next `RUN`. A host clock 3x
slower costs 3 to 4 clocks more: its commands arrive one per 3 cluster clocks, so a few of them
are not yet queued when the run ends. Inside one `RUN` of 100 only 1 clock per cycle is not running: the clock after `done`.

The system's `cluster_clk` (152.3 to 152.8 MHz) is about the same as `system_cluster` alone
(152.5 to 156.4 MHz) and below the hostlink alone (177 to 190 MHz). The slowest path is inside
a tile in both: a bank block RAM into `tile_read`. These estimates move by several percent when
a few LUTs change, as much as between seeds. On 2026-12-05, before the cluster's error handling
changed, the same two builds gave 146.0 to 148.8 MHz and 153.8 to 161.9 MHz.

## Run it

The targets are in the main directory's `Makefile`:

```bash
cd ../..                  # the main directory of the repository
tools/setup_tools.sh      # once: Yosys, Verilator, UVM into ~/tools
make lint                 # Verilator lint of lanesim, system and system_cluster, 1, 2, 3 and 16 tiles, each planted bug
make size-checks          # each build-time size check: lint with TILES, XCHG_DEPTH, PROG_DEPTH or the tile's AW out of range, or a depth not a power of two, must stop
make regress              # UVM: tiles + cluster (row level, design level), through the hostlink, then the machine (ls-regress)
make mutants              # 10 planted wiring bugs, a changed exchange entry and image, accbug2: each must show
make perf                 # clocks per simulated cycle, driven directly, through the hostlink, on lanesim
make fmax                 # clock speed of system, system_cluster and lanesim, 2 tiles, Lattice ECP5-85
make synth                # LUTs, flip-flops and RAMs of lanesim, 2 tiles, AMD 7 series
make depth                # gates on the longest path into every register of system_cluster, then of lanesim, 2 tiles
make synth AW=12          # the same with tiles of 2^12 rows: AW=<n>, 10 to 12, on any target but depth
make help                 # every target
```

`AW=<n>` sets the row address bits of every tile (the macro `LANESIM_AW`, which `tile_pkg::AW`
and `hostlink_pkg::ROW_AW` take), 10 to 12, default 10. Verilator and Yosys get the macro, the
compiler `--aw <n>`, and every output goes under `build/aw<n>/` (`build/aw12/synth/`). With 10
every path is the one without `AW`. The firmware is the same at every `AW` and stays in `build/fw/`.
`make depth` takes `AW` 10 only: `tools/depth.py` takes no macro.

## Limits

- **`system`'s tests have no CPU.** At the `system` level a controller in the testbench stands
  in for one. In `lanesim` the cpu runs the firmware, and its tests compare the machine with the
  design's RTL. They run 4 designs only: acc2, acc3, accbug2 and mac4 (the compiler's `mac12` on
  4 tiles).
- **No timing constraints between the clocks.** The synchronizers' paths are not constrained,
  so `make fmax` does not check them. Each clock's speed is for paths inside that clock.
- **Clock speed is an estimate.** Placed and routed by an open tool, not run on a board.
- **64 lanes only.** A hostlink result is one 64-bit row.
- **Toggle coverage leaves out `cycles[31:14]`.** Reaching bit 31 takes 2^31 simulated cycles,
  about 100 days of simulation (estimate). See [uvm/README.md](../uvm/README.md#coverage-model-systemenvsystem_coveragesv).

## Decisions

| Decision | Choice | Why |
|---|---|---|
| What the top level adds | Wires only, plus one `hostlink_reset` | The components are verified. Any logic here would need its own tests |
| Where the tiles are wired to the cluster | Here, in `system_cluster`, not inside the cluster | Each component compiles and is tested alone. Every connection between components lives at the top level |
| The cluster's reset | A third `hostlink_reset`, on `cluster_clk` | The cluster's reset is asynchronous. Released between two edges, its flip-flops could leave reset in different clocks |
| `ROW_LAT` | From `cluster_pkg::HOST_RD_LAT` | One number in one place |
| What decides pass or fail | The design's own RTL, 64 lanes, as on the tile and the cluster; plus a prediction of every link result | The system is right when the design runs right. The link checks catch what the design rows do not show, such as `cycles` |
| The controller | A UVM driver that runs the hostlink's command sequences | The design-level sequences of the tile run unchanged. See [uvm/README.md](../uvm/README.md) |
| `lanesim`'s logic | Wires only, plus `u_host_rst` for the CPU and `hostlink_regs` | As for `system`. The CPU's reset must leave reset on a `host_clk` edge, as the cpu requires |
| The CPU's bus | All of `0x8000_0000` and up to `hostlink_regs`, no register | The firmware needs nothing else on the bus. A register would cost a clock per access; whether the path limits `host_clk` is measured in [Numbers](#numbers) |
| The image | Streamed through the CPU's input port, never stored | The CPU's RAM does not limit the size of the design |
| Planted bugs | Wiring only: a tile number, a load kind, `done` between the hostlink and the cluster; a row's read data and a first flip-flop row between the cluster and the tiles | The components' own bugs are planted in their own testbenches. Here only the connections are new |

## Stages

- [x] 0. Specification
- [x] 1. RTL first pass and a smoke test
- [x] 2. UVM skeleton, one passing test
- [x] 3. Scoreboard and reference model
- [x] 4. Tests and assertions
- [x] 5. Coverage closure, planted bugs caught
- [x] 6. Measurements written into this page

`lanesim`:

- [x] 0. Specification
- [x] 1. RTL, lint, synthesis, clock speed
- [x] 2. Firmware
- [x] 3. Pin-level tests, planted wiring bugs
- [x] 4. The UVM judge (stage 2): Verilator beside the machine, row by row

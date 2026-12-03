# v2 against v1: how much faster (an estimate from the longest path)

Without place-and-route there is no measured clock, but the gate counts give an estimate. Model a
clock period as (gates on the longest path + 3) gate delays, the 3 being the flip-flop's
clock-to-out and setup, plus the SRAM access time S (in gate delays) on any path that starts at an
unregistered SRAM output:

| | v1 | v2 | v2 clock / v1 clock |
|---|---|---|---:|
| Logic only | 13 + 3 = 16 | 6 + 3 = 9 | **1.8x** |
| With v1's program SRAM in its path (S = 10) | S + 14 + 3 = 27 | max(S + 3, 9) = 13 | 2.1x |
| S = 20 (a slow SRAM) | 37 | 23 | 1.6x |

So about **1.8x**, in a range of 1.6x to 2.1x depending on the SRAM. (v2's SRAM stages hold
nothing but the access; v2's banks are 256 rows, which are faster than v1's 1,024, so this is if
anything low.)

**What that is per simulated cycle.** The extra stages cost 4 clocks of drain once per run, that
is once per simulated clock cycle of the design (every EDGE), not once per test. They go to zero
relative to the program length N: what stays is the bank copies (2 on the accumulator, 5.7% on
random netlists).

| Program | v1 clocks per cycle | v2 clocks per cycle | v2 time / v1 time at 1.8x clock |
|---|---:|---:|---:|
| accumulator, N = 36 (38 on v2) | 42 | 48 | 1.58x faster |
| accumulator with host I/O | 66 | 72 | 1.65x faster |
| N = 400, 5.7% copies | 406 | 433 | 1.69x faster |
| N = 4,000, 5.7% copies | 4,006 | 4,238 | 1.70x faster |

The drain could also be hidden completely by letting the next cycle's fetch start while the
previous EDGE drains (the next cycle's flip-flop reads would need the bank flipped per instruction
instead of at WB); that only pays when the host does not write inputs between cycles.

**Why the tile itself has more LUTs and flip-flops.** The design's program is the same apart from
the bank copies; what grows is the tile's hardware. Deeper stages mean every bit in flight sits in
one more register per stage (the 4 x 64-bit operands in OP and EX are 512 of the 801 extra
flip-flops; the `ff_base` tables 96, the precomputed counter about 60), and forwarding at three
stages instead of one adds two layers of 2:1 muxes on 256 bits (most of the 511 extra LUTs). On
an FPGA that is the price of the shorter paths. On an ASIC it is small next to what banking saves:
192 Kbit of SRAM, where one flip-flop is roughly the area of 5 to 10 SRAM bits, so 800 flip-flops
cost about 4,000 to 8,000 bits' worth.


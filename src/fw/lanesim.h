/* lanesim.h: the firmware's driver of the hostlink (src/fw/README.md, The driver).
 *
 * lanesim wires every address of the cpu's external bus to hostlink_regs, whose registers are
 * src/components/hostlink/README.md (Registers), version 2. CMD0, CMD1 and CMD2 hold the data,
 * bits 31:0, 63:32 and 95:64; a store to CMD3 pushes the command: op in 31:30, tile in 29:20,
 * addr in 19:0 (a LOAD: kind in 19:18, address in 17:0; a WRITE or READ: row field in 15:0).
 * The registers keep the data between commands, so a command stores only the data it uses.
 * A result is 64 bits: RSP0 = bits 31:0 (does not take it), RSP1 = bits 63:32 (takes it). */
#ifndef LANESIM_H
#define LANESIM_H

#include "cpu.h"

#define LS_REG(off)   (*(volatile unsigned *)(EXT_BASE + (off)))
#define LS_CMD0       LS_REG(0x00u)
#define LS_CMD1       LS_REG(0x04u)
#define LS_CMD2       LS_REG(0x08u)
#define LS_CMD3       LS_REG(0x0Cu)   /* a store pushes; waits while the command FIFO is full */
#define LS_STATUS     LS_REG(0x10u)   /* bit 0 a result waits, bit 1 the command FIFO has room */
#define LS_RSP0       LS_REG(0x14u)   /* waits for a result */
#define LS_RSP1       LS_REG(0x18u)   /* waits for a result, and takes it */
#define LS_SIZES      LS_REG(0x1Cu)   /* the sizes of this machine, read only */

/* CMD3 fields (src/components/hostlink/README.md, Registers). */
#define LS_C3_OP      30u
#define LS_C3_TILE    20u
#define LS_C3_KIND    18u
#define LS_TILE_MASK  0x3FFu          /* tile, 10 bits */
#define LS_LADDR_MASK 0x3FFFFu        /* address of a LOAD, 18 bits */
#define LS_ROWF_MASK  0xFFFFu         /* row field of a WRITE or READ, 16 bits */

/* SIZES fields (src/rtl/README.md, lanesim, the table under SIZES): tiles 10:0, AW 15:12, log2 of
 * the program depth 20:16, log2 of the copy table depth 28:24. */
#define LS_SZ_TILES(s)  ((s) & 0x7FFu)
#define LS_SZ_AW(s)     (((s) >> 12) & 0xFu)
#define LS_SZ_PROG(s)   (((s) >> 16) & 0x1Fu)
#define LS_SZ_XCHG(s)   (((s) >> 24) & 0x1Fu)
#define LS_SZ_DEPTHS    0x1F1F0000u     /* the two depth fields; every other bit must equal */

/* Commands (op) and the cluster's load kinds (src/components/cluster/README.md, Loading). */
#define LS_OP_WRITE        0u
#define LS_OP_RUN          1u
#define LS_OP_READ         2u
#define LS_OP_LOAD         3u
#define LS_LOAD_PROG       0u
#define LS_LOAD_FF_BASE    1u
#define LS_LOAD_XCHG       2u
#define LS_LOAD_XCHG_LEN   3u

/* LOAD instruction addr of a tile, as bits 31:0, 63:32, 95:64. 4 stores. */
void ls_load_instr(unsigned tile, unsigned addr, unsigned w0, unsigned w1, unsigned w2);
/* LOAD the first flip-flop row of a tile. 2 stores. */
void ls_load_ff_base(unsigned tile, unsigned row);
/* LOAD copy entry addr as its source word and its destination word. 3 stores. */
void ls_load_entry(unsigned addr, unsigned src, unsigned dst);
/* LOAD the copy table's length. 2 stores. */
void ls_load_len(unsigned n);
/* WRITE a row: the row field, the 64-bit value as lo, hi. 3 stores. */
void ls_write(unsigned tile, unsigned field, unsigned lo, unsigned hi);
/* RUN n simulated cycles. Its result is {31'b0, error, cycles}. 2 stores. */
void ls_run(unsigned n);
/* READ a row. Its result is the row. 1 store. */
void ls_read(unsigned tile, unsigned field);
/* Take the oldest result: returns bits 63:32, puts bits 31:0 in *lo. 2 loads. */
unsigned ls_take(unsigned *lo);

#endif

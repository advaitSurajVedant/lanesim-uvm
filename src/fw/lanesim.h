/* lanesim.h: the firmware's driver of the hostlink (src/fw/README.md, The driver).
 *
 * lanesim wires every address of the cpu's external bus to hostlink_regs, whose registers are
 * src/components/hostlink/README.md (Registers). The driver owns the hostlink's command format:
 * {op[1:0], tile[3:0], addr[11:0], data[74:0]}, held in CMD0 = data[31:0], CMD1 = data[63:32]
 * and CMD2 = {op, tile, addr, data[74:64]}; a store to CMD2 pushes the command. A result is
 * 64 bits: RSP0 = bits 31:0 (does not take it), RSP1 = bits 63:32 (takes it). */
#ifndef LANESIM_H
#define LANESIM_H

#include "cpu.h"

#define LS_REG(off)   (*(volatile unsigned *)(EXT_BASE + (off)))
#define LS_CMD0       LS_REG(0x00u)
#define LS_CMD1       LS_REG(0x04u)
#define LS_CMD2       LS_REG(0x08u)   /* a store pushes; waits while the command FIFO is full */
#define LS_STATUS     LS_REG(0x0Cu)   /* bit 0 a result waits, bit 1 the command FIFO has room */
#define LS_RSP0       LS_REG(0x10u)   /* waits for a result */
#define LS_RSP1       LS_REG(0x14u)   /* waits for a result, and takes it */

/* Commands (op) and the cluster's load kinds (src/components/cluster/README.md, Loading). */
#define LS_OP_WRITE        0u
#define LS_OP_RUN          1u
#define LS_OP_READ         2u
#define LS_OP_LOAD         3u
#define LS_LOAD_PROG       0u
#define LS_LOAD_FF_BASE    1u
#define LS_LOAD_XCHG       2u
#define LS_LOAD_XCHG_LEN   3u

/* LOAD one word of the design: kind, tile, address, the word as bits 31:0, 63:32, 74:64. */
void ls_load(unsigned kind, unsigned tile, unsigned addr, unsigned w0, unsigned w1, unsigned w2);
/* WRITE a row: field = {nb, addr[9:0]}, the 64-bit value as lo, hi. */
void ls_write(unsigned tile, unsigned field, unsigned lo, unsigned hi);
/* RUN n simulated cycles. Its result is {31'b0, error, cycles}. */
void ls_run(unsigned n);
/* READ a row. Its result is the row. */
void ls_read(unsigned tile, unsigned field);
/* Take the oldest result: returns bits 63:32, puts bits 31:0 in *lo. */
unsigned ls_take(unsigned *lo);

#endif

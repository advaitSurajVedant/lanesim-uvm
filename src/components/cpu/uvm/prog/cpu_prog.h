/* cpu_prog.h: what the test programs of the cpu share: the register addresses (sw/cpu.h), the
 * mailbox (uvm/cpu/cpu_uvm_pkg.sv) and a random number generator. */
#ifndef CPU_PROG_H
#define CPU_PROG_H

#include "cpu.h"

/* The mailbox: words the testbench presets in the bus responder's memory. */
#define MBOX_MODE  (*(volatile unsigned *)0x80000000u)
#define MBOX_SEED  (*(volatile unsigned *)0x80000004u)
#define MBOX_COUNT (*(volatile unsigned *)0x80000008u)

/* A small random number generator (xorshift32). */
static inline unsigned rnd(unsigned *s)
{
	unsigned x = *s ? *s : 0x2545f491u;
	x ^= x << 13;
	x ^= x >> 17;
	x ^= x << 5;
	*s = x;
	return x;
}

#endif

/* cpu_prog.h: what the test programs of the cpu share: the status registers, the input stream,
 * the external bus and the mailbox (src/components/cpu/README.md, memory map; uvm/cpu/cpu_uvm_pkg.sv, the mailbox). */
#ifndef CPU_PROG_H
#define CPU_PROG_H

#define STATUS     (*(volatile unsigned *)0x40000000u)
#define VALUE      (*(volatile unsigned *)0x40000004u)
#define IN_DATA    (*(volatile unsigned *)0x40000008u)
#define IN_STATUS  (*(volatile unsigned *)0x4000000Cu)
#define EXT_BASE   0x80000000u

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

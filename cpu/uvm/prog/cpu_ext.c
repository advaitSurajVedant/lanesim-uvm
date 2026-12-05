/* cpu_ext.c: transfers on the external bus (cpu_ext_test, cpu_reset_test).
 *
 *   1  MBOX_COUNT random accesses (word, half or byte, store then load) at random addresses
 *      from 0x8001_0000 up to 0xFFFF_FFFF, each read checked at once, signed and unsigned
 *   2  four stores, then four loads, back to back, at 0x8000_1000
 *   3  a function copied to 0x8000_2000 and called there: its instructions are fetched from
 *      the bus, between its own loads and stores
 *
 * Returns 0, or the number of the step that read a wrong value. The seed is MBOX_SEED. */
#include "cpu_prog.h"

/* lw a1, 0(a0); sw a1, 4(a0); lw a0, 4(a0); ret: position independent, so it runs anywhere */
__asm__(".text\n\t.align 2\n\t.globl ext_body\n"
        "ext_body:\n\tlw a1, 0(a0)\n\tsw a1, 4(a0)\n\tlw a0, 4(a0)\n\tret\n"
        "\t.globl ext_body_end\next_body_end:\n");
extern unsigned ext_body[], ext_body_end[];

#define W(a) (*(volatile unsigned *)(a))
#define H(a) (*(volatile unsigned short *)(a))
#define SH(a) (*(volatile short *)(a))
#define B(a) (*(volatile unsigned char *)(a))
#define SB(a) (*(volatile signed char *)(a))

int main(void)
{
	unsigned s = MBOX_SEED;
	unsigned n = MBOX_COUNT ? MBOX_COUNT : 100;

	for (unsigned i = 0; i < n; i++) {
		unsigned a = 0x80010000u | (rnd(&s) & 0x7ffffffcu);
		unsigned v = rnd(&s);
		switch (v % 3) {
		case 0:
			W(a) = v;
			if (W(a) != v) return 1;
			break;
		case 1:
			a += v & 2;
			H(a) = (unsigned short)v;
			if (H(a) != (v & 0xffffu)) return 1;
			if (SH(a) != (short)v) return 1;
			break;
		default:
			a += v & 3;
			B(a) = (unsigned char)v;
			if (B(a) != (v & 0xffu)) return 1;
			if (SB(a) != (signed char)v) return 1;
			break;
		}
	}

	{
		volatile unsigned *q = (volatile unsigned *)0x80001000u;
		unsigned v0 = rnd(&s), v1 = rnd(&s), v2 = rnd(&s), v3 = rnd(&s);
		unsigned r0, r1, r2, r3;
		q[0] = v0; q[1] = v1; q[2] = v2; q[3] = v3;
		r0 = q[0]; r1 = q[1]; r2 = q[2]; r3 = q[3];
		if (r0 != v0 || r1 != v1 || r2 != v2 || r3 != v3) return 2;
	}

	{
		volatile unsigned *code = (volatile unsigned *)0x80002000u;
		volatile unsigned *q = (volatile unsigned *)0x80001100u;
		unsigned (*f)(volatile unsigned *) = (unsigned (*)(volatile unsigned *))0x80002000u;
		unsigned v = rnd(&s);
		for (unsigned *p = ext_body; p < ext_body_end; p++) code[p - ext_body] = *p;
		q[0] = v;
		if (f(q) != v) return 3;
	}
	return 0;
}

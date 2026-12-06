/* cpu_status.c: the status and value registers (cpu_status_test).
 *
 *   1  every pattern of done, pass, fail written to the status register and read back
 *   2  status written by a half and by a byte store that enable byte 0; byte stores to bytes
 *      1 to 3 and a half store to bytes 2 and 3, which must change nothing
 *   3  value written as a word, as halves and as bytes, and read back as words, halves and
 *      bytes, signed and unsigned
 *   4  value written all ones, then all zeros, and read back: every bit rises and falls
 *
 * Returns 0, or the number of the step that read a wrong value. done is high for a few clocks
 * at a time only, so the test does not take it for the end of the program. */
#include "cpu_prog.h"

#define ST_W  (*(volatile unsigned *)0x40000000u)
#define ST_H0 (*(volatile unsigned short *)0x40000000u)
#define ST_H1 (*(volatile unsigned short *)0x40000002u)
#define ST_B(k) (*(volatile unsigned char *)(0x40000000u + (k)))
#define VA_W  (*(volatile unsigned *)0x40000004u)
#define VA_H(k) (*(volatile unsigned short *)(0x40000004u + 2 * (k)))
#define VA_SH(k) (*(volatile short *)(0x40000004u + 2 * (k)))
#define VA_B(k) (*(volatile unsigned char *)(0x40000004u + (k)))
#define VA_SB(k) (*(volatile signed char *)(0x40000004u + (k)))

int main(void)
{
	for (unsigned p = 0; p < 8; p++) {
		ST_W = p | 0xfffffff8u;           /* the other bits are not stored */
		if (ST_W != p) return 1;
	}
	ST_W = 0;

	ST_H0 = 0x0006u;                          /* pass, fail */
	if (ST_W != 6u) return 2;
	ST_B(0) = 0x02u;                          /* pass */
	if (ST_W != 2u || ST_B(0) != 2u || ST_H0 != 2u) return 2;
	ST_B(1) = 0xffu;
	ST_B(2) = 0xffu;
	ST_B(3) = 0xffu;
	ST_H1 = 0xffffu;
	if (ST_W != 2u || ST_B(1) != 0u || ST_H1 != 0u) return 2;
	ST_W = 0;

	VA_W = 0x8091a2b3u;
	if (VA_W != 0x8091a2b3u) return 3;
	VA_H(0) = 0xc4d5u;
	VA_H(1) = 0x0617u;
	if (VA_W != 0x0617c4d5u || VA_H(0) != 0xc4d5u || VA_SH(0) != (short)0xc4d5) return 3;
	for (unsigned k = 0; k < 4; k++) VA_B(k) = (unsigned char)(0x7f + k);
	if (VA_W != 0x8281807fu) return 3;
	if (VA_B(0) != 0x7fu || VA_SB(0) != 0x7f || VA_B(3) != 0x82u || VA_SB(3) != (signed char)0x82)
		return 3;
	VA_W = 0xffffffffu;
	if (VA_W != 0xffffffffu) return 4;
	VA_W = 0;
	if (VA_W != 0u) return 4;
	VA_W = 0x5ca1ab1eu;
	return 0;
}

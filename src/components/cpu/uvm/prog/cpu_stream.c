/* cpu_stream.c: the input stream (cpu_stream_test, cpu_stream_reset_test, cpu_stream_ext_test).
 *
 *   1  stores of every width to IN_DATA and IN_STATUS: they must take nothing and set no fault
 *   2  one word from the stream: the length n (only bits 9:0 are used, so at most 1,023)
 *   3  n words from the stream, each stored to the external bus at ECHO + 4 * (1 + i); n goes to
 *      ECHO. The testbench compares them with the words it offered
 *
 * MBOX_MODE bits 1:0 say how a word is read:
 *   0  a load of IN_DATA, which waits for the word
 *   1  poll IN_STATUS until bit 0 is 1, then a load of IN_DATA
 *   2  by i % 4: 0 a load that waits; 1 poll first; 2 a byte load (lbu) of byte (i / 4) % 4;
 *      3 a half-word load (lhu) of half (i / 4) % 2. A narrow load also takes the whole word
 * MBOX_MODE bit 4: load each stored word back from the bus and compare.
 *
 * Returns 0, or 1 if a word loaded back from the bus differs. */
#include "cpu_prog.h"

#define ECHO   ((volatile unsigned *)0x80004000u)
#define IN_B(k) (*(volatile unsigned char *)(0x40000008u + (k)))
#define IN_H(k) (*(volatile unsigned short *)(0x40000008u + 2 * (k)))
#define IN_ST_B(k) (*(volatile unsigned char *)(0x4000000Cu + (k)))
#define IN_ST_H(k) (*(volatile unsigned short *)(0x4000000Cu + 2 * (k)))

static unsigned wait_word(void)
{
	while (!(IN_STATUS & 1u))
		;
	return IN_DATA;
}

int main(void)
{
	unsigned mode = MBOX_MODE;
	unsigned how = mode & 3u;
	unsigned n;

	/* stores that are ignored: word, halves, bytes, to both registers */
	IN_DATA = 0xdeadbeefu;
	IN_H(0) = 0x1111u;
	IN_H(1) = 0x2222u;
	for (unsigned k = 0; k < 4; k++)
		IN_B(k) = (unsigned char)k;
	IN_STATUS = 0xffffffffu;
	IN_ST_H(0) = 0xffffu;
	IN_ST_H(1) = 0xffffu;
	for (unsigned k = 0; k < 4; k++)
		IN_ST_B(k) = 0xffu;

	n = (how == 1 ? wait_word() : IN_DATA) & 0x3ffu;
	ECHO[0] = n;
	for (unsigned i = 0; i < n; i++) {
		unsigned sel = how == 2 ? i % 4 : how;
		unsigned v;
		switch (sel) {
		case 0:
			v = IN_DATA;
			break;
		case 1:
			v = wait_word();
			break;
		case 2:
			v = IN_B((i / 4) % 4);
			break;
		default:
			v = IN_H((i / 4) % 2);
			break;
		}
		ECHO[1 + i] = v;
		if ((mode & 16u) && ECHO[1 + i] != v)
			return 1;
	}
	return 0;
}

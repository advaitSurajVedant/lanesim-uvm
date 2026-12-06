/* lanesim.c: the firmware's driver of the hostlink (lanesim.h). Every function is a few stores or
 * loads; each waits on the bus while the hostlink has no room or no result. */
#include "lanesim.h"

/* CMD2: {op[1:0], tile[3:0], addr[11:0], data[74:64]} in bits 28:0. */
static inline unsigned cmd2(unsigned op, unsigned tile, unsigned addr, unsigned top)
{
	return (op << 27) | ((tile & 0xFu) << 23) | ((addr & 0xFFFu) << 11) | (top & 0x7FFu);
}

void ls_load(unsigned kind, unsigned tile, unsigned addr, unsigned w0, unsigned w1, unsigned w2)
{
	LS_CMD0 = w0;
	LS_CMD1 = w1;
	LS_CMD2 = cmd2(LS_OP_LOAD, tile, ((kind & 3u) << 10) | (addr & 0x3FFu), w2);
}

void ls_write(unsigned tile, unsigned field, unsigned lo, unsigned hi)
{
	LS_CMD0 = lo;
	LS_CMD1 = hi;
	LS_CMD2 = cmd2(LS_OP_WRITE, tile, field & 0x7FFu, 0);
}

void ls_run(unsigned n)
{
	LS_CMD0 = n;
	LS_CMD2 = cmd2(LS_OP_RUN, 0, 0, 0);
}

void ls_read(unsigned tile, unsigned field)
{
	LS_CMD2 = cmd2(LS_OP_READ, tile, field & 0x7FFu, 0);
}

unsigned ls_take(unsigned *lo)
{
	*lo = LS_RSP0;
	return LS_RSP1;
}

/* lanesim.c: the firmware's driver of the hostlink (lanesim.h). Every function is a few stores or
 * loads; each waits on the bus while the hostlink has no room or no result. A command stores
 * only the data registers it uses: the cluster takes a first flip-flop row and a length from the
 * low bits, a copy entry from bits 57:0, a RUN from bits 31:0. */
#include "lanesim.h"

/* CMD3 of a LOAD: op, tile, kind in 19:18, address in 17:0. */
static inline unsigned cmd3_load(unsigned tile, unsigned kind, unsigned addr)
{
	return (LS_OP_LOAD << LS_C3_OP) | ((tile & LS_TILE_MASK) << LS_C3_TILE) |
	       (kind << LS_C3_KIND) | (addr & LS_LADDR_MASK);
}

/* CMD3 of any other op: op, tile, row field in 15:0. */
static inline unsigned cmd3_row(unsigned op, unsigned tile, unsigned field)
{
	return (op << LS_C3_OP) | ((tile & LS_TILE_MASK) << LS_C3_TILE) | (field & LS_ROWF_MASK);
}

void ls_load_instr(unsigned tile, unsigned addr, unsigned w0, unsigned w1, unsigned w2)
{
	LS_CMD0 = w0;
	LS_CMD1 = w1;
	LS_CMD2 = w2;
	LS_CMD3 = cmd3_load(tile, LS_LOAD_PROG, addr);
}

void ls_load_ff_base(unsigned tile, unsigned row)
{
	LS_CMD0 = row;
	LS_CMD3 = cmd3_load(tile, LS_LOAD_FF_BASE, 0);
}

void ls_load_entry(unsigned addr, unsigned src, unsigned dst)
{
	LS_CMD0 = src;
	LS_CMD1 = dst;
	LS_CMD3 = cmd3_load(0, LS_LOAD_XCHG, addr);
}

void ls_load_len(unsigned n)
{
	LS_CMD0 = n;
	LS_CMD3 = cmd3_load(0, LS_LOAD_XCHG_LEN, 0);
}

void ls_write(unsigned tile, unsigned field, unsigned lo, unsigned hi)
{
	LS_CMD0 = lo;
	LS_CMD1 = hi;
	LS_CMD3 = cmd3_row(LS_OP_WRITE, tile, field);
}

void ls_run(unsigned n)
{
	LS_CMD0 = n;
	LS_CMD3 = cmd3_row(LS_OP_RUN, 0, 0);
}

void ls_read(unsigned tile, unsigned field)
{
	LS_CMD3 = cmd3_row(LS_OP_READ, tile, field);
}

unsigned ls_take(unsigned *lo)
{
	*lo = LS_RSP0;
	return LS_RSP1;
}

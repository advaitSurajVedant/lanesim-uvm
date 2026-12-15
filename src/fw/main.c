/* main.c: the firmware of lanesim (src/fw/README.md). Takes the image from the input stream and
 * passes it on to the tiles, keeping only the map of input and output rows; takes the plan
 * (seed, steps, run_max); runs the steps; reports. main returns 0 for pass, 1 for fail, after
 * writing VALUE; cpu_start.S then sets done with pass or fail.
 *
 * The limits on the image (tiles, instructions, copy entries, starting rows) come from SIZES,
 * read once, so one binary serves every configuration.
 *
 * RV32I with no libgcc: no *, / or % on variables. No .data: a reset restarts here with the RAM
 * as the last run left it, and cpu_start.S clears .bss. */
#include "cpu.h"
#include "lanesim.h"

#define LS_MARK       0x4C534D32u   /* the image's first word, LSM2 */
#define LS_MAX_IN     256u          /* input rows kept in RAM */
#define LS_MAX_OUT    256u          /* output rows kept in RAM */
#define LS_MAX_STEPS  0x0FFFFFFFu   /* the step fits the 28-bit detail */
#define LS_UNREAD     8u            /* READ results not yet taken, at most */
#define LS_SEED0      0x2545F491u   /* the generator's seed for seed 0 */

/* Report codes (README, Reports). */
#define LS_BAD_IMAGE  1u
#define LS_BAD_PLAN   2u
#define LS_BAD_RUN    3u
#define LS_CHECK      4u

static unsigned in_rows[LS_MAX_IN];     /* {first, 5'b0, tile[9:0], field[15:0]} */
static unsigned out_rows[LS_MAX_OUT];   /* {check, 5'b0, tile[9:0], field[15:0]} */
static unsigned n_in, n_out;

/* The sum: a rotation left by 5, then an add. */
static inline unsigned ls_sum(unsigned s, unsigned w)
{
	return (s << 5) + (s >> 27) + w;
}

/* The generator: 32-bit xorshift. */
static inline unsigned ls_rnd(unsigned *x)
{
	unsigned v = *x;
	v ^= v << 13; v ^= v >> 17; v ^= v << 5;
	*x = v;
	return v;
}

static inline unsigned row_tile(unsigned r)  { return (r >> 16) & LS_TILE_MASK; }
static inline unsigned row_field(unsigned r) { return r & LS_ROWF_MASK; }
static inline unsigned row_flag(unsigned r)  { return r >> 31; }

static unsigned img_sum;                /* the sum of the image's words so far */

/* The next word of the image, added to its sum. */
static unsigned next(void)
{
	unsigned w = IN_DATA;
	img_sum = ls_sum(img_sum, w);
	return w;
}

static int fail(unsigned code, unsigned detail)
{
	VALUE = (code << 28) | (detail & 0x0FFFFFFFu);
	return 1;
}

/* Load the image as it arrives. Returns 0, or the detail of code 1. */
static unsigned load_image(void)
{
	unsigned sizes, img, tiles, n, i, t, want;

	img_sum = 0;
	if (next() != LS_MARK)
		return 1;
	/* The image's tiles, AW and reserved bits must equal the machine's; its two depths may be
	 * smaller. */
	sizes = LS_SIZES;
	img = next();
	if (((img ^ sizes) & ~LS_SZ_DEPTHS) != 0 ||
	    LS_SZ_PROG(img) > LS_SZ_PROG(sizes) || LS_SZ_XCHG(img) > LS_SZ_XCHG(sizes))
		return 2;
	tiles = LS_SZ_TILES(sizes);
	for (t = 0; t < tiles; t++) {
		n = next();
		if (n > (1u << LS_SZ_PROG(sizes)))
			return 3;
		for (i = 0; i < n; i++) {
			unsigned w0 = next();
			unsigned w1 = next();
			unsigned w2 = next();
			ls_load_instr(t, i, w0, w1, w2);
		}
		ls_load_ff_base(t, next());
	}
	n = next();
	if (n > (1u << LS_SZ_XCHG(sizes)))
		return 4;
	for (i = 0; i < n; i++) {
		unsigned src = next();
		unsigned dst = next();
		ls_load_entry(i, src, dst);
	}
	ls_load_len(n);
	n = next();
	if (n > (tiles << LS_SZ_AW(sizes)))
		return 5;
	for (i = 0; i < n; i++) {
		unsigned r = next();
		unsigned v = row_flag(r) ? 0xFFFFFFFFu : 0;
		ls_write(row_tile(r), row_field(r), v, v);
	}
	n_in = next();
	if (n_in > LS_MAX_IN)
		return 6;
	for (i = 0; i < n_in; i++)
		in_rows[i] = next();
	if (n_in > 0 && !row_flag(in_rows[0]))
		return 6;
	n_out = next();
	if (n_out > LS_MAX_OUT)
		return 7;
	for (i = 0; i < n_out; i++)
		out_rows[i] = next();
	want = img_sum;
	if (IN_DATA != want)
		return 8;
	return 0;
}

int main(void)
{
	unsigned d, seed, steps, run_max, x, step, total, sum;

	d = load_image();
	if (d)
		return fail(LS_BAD_IMAGE, d);

	seed = IN_DATA;
	steps = IN_DATA;
	run_max = IN_DATA;
	if (steps == 0 || steps > LS_MAX_STEPS)
		return fail(LS_BAD_PLAN, 2);
	if (run_max == 0 || (run_max & (run_max - 1)))
		return fail(LS_BAD_PLAN, 3);

	x = seed ? seed : LS_SEED0;
	total = 0;
	sum = 0;
	for (step = 1; step <= steps; step++) {
		unsigned lo = 0, hi = 0, n, k, taken, fired;

		for (k = 0; k < n_in; k++) {
			unsigned r = in_rows[k];
			if (row_flag(r)) {
				lo = ls_rnd(&x);
				hi = ls_rnd(&x);
			}
			ls_write(row_tile(r), row_field(r), lo, hi);
		}
		n = (ls_rnd(&x) & (run_max - 1)) + 1;
		ls_run(n);
		total += n;
		hi = ls_take(&lo);
		if (hi != 0 || lo != total)
			return fail(LS_BAD_RUN, step);

		taken = 0;
		fired = 0;
		for (k = 0; k < n_out || taken < n_out; ) {
			if (k < n_out && k - taken < LS_UNREAD) {
				ls_read(row_tile(out_rows[k]), row_field(out_rows[k]));
				k++;
				continue;
			}
			hi = ls_take(&lo);
			sum = ls_sum(ls_sum(sum, lo), hi);
			if (row_flag(out_rows[taken]) && (lo | hi))
				fired = 1;
			taken++;
		}
		if (fired)
			return fail(LS_CHECK, step);
	}
	VALUE = sum;
	return 0;
}

/* cpu_selfcheck.c: a smoke test of the core as configured (cpu_selfcheck_test). Not verification
 * of RV32I: the core is verified upstream. Each check runs one instruction on operands the
 * compiler cannot see and compares the result with a constant worked out by hand. The first
 * check that fails sets value to its number and main returns it, so cpu_start.S writes fail.
 *
 * Covered: lui, auipc, jal, jalr, the six branches, the loads lb, lh, lw, lbu, lhu, the stores
 * sb, sh, sw, and every ALU instruction with a register or an immediate operand. */
#include "cpu_prog.h"

static volatile unsigned in[4] = {0x80000001u, 0x0000000fu, 0xfffffff0u, 31u};
static volatile unsigned buf[4];

#define RR(op, a, b) ({ unsigned r_; \
	__asm__ volatile (op " %0, %1, %2" : "=r"(r_) : "r"(a), "r"(b)); r_; })
#define RI(op, a, imm) ({ unsigned r_; \
	__asm__ volatile (op " %0, %1, %2" : "=r"(r_) : "r"(a), "i"(imm)); r_; })
/* 1 if the branch is taken */
#define BR(op, a, b) ({ unsigned r_; \
	__asm__ volatile ("li %0, 1\n\t" op " %1, %2, 1f\n\tli %0, 0\n1:" \
	                  : "=&r"(r_) : "r"(a), "r"(b)); r_; })
#define LD(op, p) ({ unsigned r_; \
	__asm__ volatile (op " %0, 0(%1)" : "=r"(r_) : "r"(p) : "memory"); r_; })
#define ST(op, v, p) __asm__ volatile (op " %0, 0(%1)" : : "r"(v), "r"(p) : "memory")

static int n;                     /* number of the current check */
#define CHECK(x) do { n++; if (!(x)) { VALUE = (unsigned)n; return n; } } while (0)

static unsigned __attribute__((noinline)) add3(unsigned a, unsigned b, unsigned c)
{
	return a + b + c;
}

static unsigned (*volatile fp)(unsigned, unsigned, unsigned) = add3;

int main(void)
{
	unsigned a = in[0], b = in[1], c = in[2], s = in[3];
	unsigned char *p = (unsigned char *)buf;

	/* register and register */
	CHECK(RR("add", a, b) == 0x80000010u);
	CHECK(RR("sub", b, a) == 0x8000000eu);
	CHECK(RR("and", a, c) == 0x80000000u);
	CHECK(RR("or", b, c) == 0xffffffffu);
	CHECK(RR("xor", a, c) == 0x7ffffff1u);
	CHECK(RR("sll", b, s) == 0x80000000u);
	CHECK(RR("srl", a, s) == 0x00000001u);
	CHECK(RR("sra", a, s) == 0xffffffffu);
	CHECK(RR("sra", c, b) == 0xffffffffu);
	CHECK(RR("srl", c, b) == 0x0001ffffu);
	CHECK(RR("slt", a, b) == 1u);
	CHECK(RR("slt", b, a) == 0u);
	CHECK(RR("sltu", a, b) == 0u);
	CHECK(RR("sltu", b, a) == 1u);
	/* register and immediate */
	CHECK(RI("addi", b, -16) == 0xffffffffu);
	CHECK(RI("andi", c, 0x7f) == 0x70u);
	CHECK(RI("ori", a, 0x70) == 0x80000071u);
	CHECK(RI("xori", c, -1) == 0x0000000fu);
	CHECK(RI("slti", c, -15) == 1u);
	CHECK(RI("sltiu", c, -15) == 1u && RI("sltiu", c, -16) == 0u);
	CHECK(RI("slli", a, 4) == 0x00000010u);
	CHECK(RI("srli", c, 4) == 0x0fffffffu);
	CHECK(RI("srai", a, 4) == 0xf8000000u);
	{
		unsigned u, pc1, pc2;
		__asm__ volatile ("lui %0, 0xabcde" : "=r"(u));
		CHECK(u == 0xabcde000u);
		__asm__ volatile ("auipc %0, 0\n\tauipc %1, 1" : "=r"(pc1), "=r"(pc2));
		CHECK(pc2 - pc1 == 0x1004u);
	}
	/* branches: taken and not taken */
	CHECK(BR("beq", b, b) == 1u && BR("beq", a, b) == 0u);
	CHECK(BR("bne", a, b) == 1u && BR("bne", b, b) == 0u);
	CHECK(BR("blt", a, b) == 1u && BR("blt", b, a) == 0u);
	CHECK(BR("bge", b, a) == 1u && BR("bge", a, b) == 0u && BR("bge", b, b) == 1u);
	CHECK(BR("bltu", b, a) == 1u && BR("bltu", a, b) == 0u);
	CHECK(BR("bgeu", a, b) == 1u && BR("bgeu", b, a) == 0u && BR("bgeu", a, a) == 1u);
	/* jal (a direct call) and jalr (a call through a pointer, and the returns) */
	CHECK(add3(a, b, c) == 0x80000000u);
	CHECK(fp(b, b, b) == 0x2du);
	/* stores and loads of every width and sign */
	ST("sw", 0x8899aabbu, &buf[0]);
	ST("sw", 0u, &buf[1]);
	CHECK(LD("lw", &buf[0]) == 0x8899aabbu);
	CHECK(LD("lb", p + 0) == 0xffffffbbu && LD("lbu", p + 0) == 0xbbu);
	CHECK(LD("lb", p + 3) == 0xffffff88u && LD("lbu", p + 3) == 0x88u);
	CHECK(LD("lh", p + 0) == 0xffffaabbu && LD("lhu", p + 0) == 0xaabbu);
	CHECK(LD("lh", p + 2) == 0xffff8899u && LD("lhu", p + 2) == 0x8899u);
	ST("sb", 0x11u, p + 4);
	ST("sb", 0x7fu, p + 7);
	ST("sh", 0x1234u, p + 8);
	ST("sh", 0x5678u, p + 10);
	CHECK(LD("lw", &buf[1]) == 0x7f000011u);
	CHECK(LD("lb", p + 7) == 0x7fu && LD("lh", p + 4) == 0x11u);
	CHECK(LD("lw", &buf[2]) == 0x56781234u);
	CHECK(LD("lh", p + 10) == 0x5678u);
	VALUE = (unsigned)n;              /* the number of checks that passed */
	return 0;
}

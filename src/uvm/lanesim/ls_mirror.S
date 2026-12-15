# ls_mirror.S: a program in place of the firmware, for ls_mirror_test (src/uvm/README.md, Machine,
# J12). Built with the cpu's start code (src/components/cpu/sw/). Every address from 0x8000_0000 up
# reaches hostlink_regs, which decodes bus_addr[4:2] only, so its registers repeat every 32 bytes
# (src/rtl/README.md, lanesim). For k = 5 to 30 the program uses the registers at
# 0x8000_0000 + 2^k: it WRITEs lo = 2^k, hi = 2^k ^ 0x5A5A5A5A to row 600 of tile 0, stores ~lo and
# ~hi to CMD0 and CMD1 (so the row's value is in no register), READs the row back and takes the
# result from RSP0 and RSP1. The registers are the hostlink's (src/components/hostlink/README.md,
# Registers): CMD0 0x00, CMD1 0x04, a store to CMD3 0x0C pushes op in 31:30, tile in 29:20, the
# row field in 15:0; RSP0 0x14, RSP1 0x18. It adds each word taken to the firmware's sum
# (src/fw/README.md: s = (s << 5) + (s >> 27) + w), lo then hi, writes the sum to VALUE and returns
# 0: done and pass. The test computes the same sum from the words it expects. VALUE is first set
# to all ones, so every bit of it rises, and each bit that is 0 in the sum falls before done.
	.section .text
	.globl	main
main:
	li	t0, 0x40000004		# VALUE
	li	t1, -1
	sw	t1, 0(t0)		# all ones
	li	s0, 0x80000000		# EXT_BASE
	li	s1, 5			# k
	li	s2, 31			# k stops here
	li	s3, 0			# the sum
	li	s4, 0x5A5A5A5A
	li	s5, 600			# CMD3 of a WRITE: op 0, tile 0, row field 600
	li	s6, (2 << 30) | 600	# CMD3 of a READ of the same row: op 2
1:	li	t0, 1
	sll	t0, t0, s1		# 2^k
	or	t1, s0, t0		# the registers, mirrored at 2^k
	xor	t2, t0, s4		# hi
	sw	t0, 0(t1)		# CMD0 = lo
	sw	t2, 4(t1)		# CMD1 = hi
	sw	s5, 12(t1)		# CMD3: push the WRITE
	not	t5, t0
	not	t6, t2
	sw	t5, 0(t1)		# CMD0 = ~lo: the result must come from the row, not from a register
	sw	t6, 4(t1)		# CMD1 = ~hi
	sw	s6, 12(t1)		# CMD3: push the READ
	lw	t3, 20(t1)		# RSP0: bits 31:0, waits for the result
	lw	t4, 24(t1)		# RSP1: bits 63:32, takes it
	slli	t5, s3, 5
	srli	t6, s3, 27
	add	s3, t5, t6
	add	s3, s3, t3
	slli	t5, s3, 5
	srli	t6, s3, 27
	add	s3, t5, t6
	add	s3, s3, t4
	addi	s1, s1, 1
	blt	s1, s2, 1b
	li	t0, 0x40000004		# VALUE
	sw	s3, 0(t0)
	li	a0, 0
	ret

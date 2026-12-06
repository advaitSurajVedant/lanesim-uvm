# cpu_perf.S: clocks per instruction, by class (cpu_perf_test).
#
# Each block writes its number to the value register, then runs N = 32 instructions of one
# class. The testbench counts the clocks from one change of value to the next. Block 1 is
# empty: its count is the cost of the marker itself, which the testbench subtracts.
# The external blocks need the external bus to answer at once (cpu_perf_test sets 0 waits).
# Block 21 reads 32 words of the input stream: cpu_perf_test offers them back to back, or with
# a gap after each take.
	.equ	N, 32
	.macro	mark id
	li	t6, \id
	sw	t6, 4(s0)
	.endm

	.text
	.globl	main
main:
	li	s0, 0x40000000		# status registers
	la	s1, perf_data		# RAM data
	li	s2, 0x80000000		# external bus
	li	t0, 1
	li	t1, 3
	mark	1			# empty
	mark	2			# ALU reg + imm
	.rept	N
	addi	t2, t2, 1
	.endr
	mark	3			# ALU reg + reg
	.rept	N
	add	t2, t2, t1
	.endr
	mark	4			# lui
	.rept	N
	lui	t2, 0x12345
	.endr
	mark	5			# compare reg + reg
	.rept	N
	sltu	t2, t1, t0
	.endr
	mark	6			# shift by 1
	.rept	N
	slli	t2, t1, 1
	.endr
	mark	7			# shift by 31
	.rept	N
	slli	t2, t1, 31
	.endr
	mark	8			# branch not taken
	.rept	N
	bne	zero, zero, .+4
	.endr
	mark	9			# branch taken
	.rept	N
	beq	zero, zero, .+4
	.endr
	mark	10			# jal
	.rept	N
	jal	zero, .+4
	.endr
	mark	11			# auipc + jalr (block 12 has auipc alone)
	.rept	N
	auipc	t3, 0
	jalr	zero, 8(t3)
	.endr
	mark	12			# auipc
	.rept	N
	auipc	t3, 0
	.endr
	mark	13			# load word, RAM
	.rept	N
	lw	t2, 0(s1)
	.endr
	mark	14			# load byte, RAM
	.rept	N
	lb	t2, 1(s1)
	.endr
	mark	15			# store word, RAM
	.rept	N
	sw	t1, 4(s1)
	.endr
	mark	16			# store byte, RAM
	.rept	N
	sb	t1, 5(s1)
	.endr
	mark	17			# load word, external bus
	.rept	N
	lw	t2, 0(s2)
	.endr
	mark	18			# store word, external bus
	.rept	N
	sw	t1, 4(s2)
	.endr
	mark	19			# load, status register
	.rept	N
	lw	t2, 0(s0)
	.endr
	mark	20			# store, status register (writes 0)
	.rept	N
	sw	zero, 0(s0)
	.endr
	mark	21			# load word, IN_DATA
	.rept	N
	lw	t2, 8(s0)
	.endr
	mark	22			# load, IN_STATUS
	.rept	N
	lw	t2, 12(s0)
	.endr
	mark	23			# end
	li	a0, 0
	ret

	.data
	.align	2
perf_data:
	.word	0x11223344, 0, 0, 0

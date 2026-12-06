# cpu_fault.S: each cause of fault, one per run (cpu_fault_test, cpu_reset_test).
#
# MBOX_MODE picks what the program does, MBOX_COUNT picks an unmapped address from the table.
#
#   mode  does                                                ends in
#   ----  --------------------------------------------------  ------------------------------
#   0     nothing                                             pass, no fault
#   1     a load from the unmapped address                    pass, fault (the load reads 0)
#   2     stores of every width to the unmapped address        pass, fault
#   3     an illegal instruction (all zeros)                  trap
#   4     ebreak                                              trap
#   5     a load word from an address that is 2 mod 4          trap
#   6     a store half to an odd address                      trap
#   7     a store word to an address that is 1 mod 4          trap
#   8     a jump to an address that is 2 mod 4                trap
#   9     a jump to the unmapped address: the fetch reads 0   trap
#
# Assembly, because C cannot ask for these. Returns 0 (pass) where it does not trap, or 1 if a
# load from an unmapped address did not read 0.

	.text
	.globl	main
main:
	li	a7, 0x80000000
	lw	t0, 0(a7)		# MBOX_MODE
	lw	t1, 8(a7)		# MBOX_COUNT: index into unmapped
	andi	t1, t1, 7
	li	t2, 5
	bltu	t1, t2, 0f
	li	t1, 0
0:	slli	t1, t1, 2
	la	t2, unmapped
	add	t2, t2, t1
	lw	s0, 0(t2)		# the unmapped address
	la	s1, scratch		# a RAM word
	slli	t0, t0, 2
	la	t2, modes
	add	t2, t2, t0
	lw	t2, 0(t2)
	jr	t2

m_none:
	li	a0, 0
	ret
m_read:
	lw	t3, 0(s0)
	li	a0, 1
	bnez	t3, 1f
	li	a0, 0
1:	ret
m_write:
	sw	zero, 0(s0)
	sh	zero, 0(s0)
	sh	zero, 2(s0)
	sb	zero, 0(s0)
	sb	zero, 1(s0)
	sb	zero, 2(s0)
	sb	zero, 3(s0)
	li	a0, 0
	ret
m_illegal:
	.word	0x00000000
	j	m_none
m_ebreak:
	ebreak
	j	m_none
m_lw2:
	lw	t3, 2(s1)
	j	m_none
m_sh1:
	li	t3, 0x1234
	sh	t3, 1(s1)
	j	m_none
m_sw1:
	li	t3, 0x5a5a5a5a
	sw	t3, 5(s1)
	j	m_none
m_jump2:
	la	t3, m_none
	jalr	zero, 2(t3)
	j	m_none
m_jump_unmapped:
	jalr	zero, 0(s0)
	j	m_none

	.section .rodata
	.align	2
modes:
	.word	m_none, m_read, m_write, m_illegal, m_ebreak, m_lw2, m_sh1, m_sw1, m_jump2
	.word	m_jump_unmapped
unmapped:
	.word	0x00004000, 0x20000000, 0x3ffffffc, 0x40000010, 0x7ffffffc

	.data
	.align	2
scratch:
	.word	0, 0, 0, 0

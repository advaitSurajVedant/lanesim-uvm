# cpu_start.S: the start of every program of the cpu (the test programs in uvm/prog/, the firmware in
# src/fw/).
#
# The core starts at address 0 with the stack pointer at the top of the RAM (the cpu sets
# STACKADDR). This clears .bss, calls main and reports its result on the status register:
# main returns 0 for pass, anything else for fail. Then it waits in a loop.
#
# The RAM is not reloaded by a reset, so a program must not rely on .data it changed before.
	.section .text.start, "ax"
	.globl	_start
_start:
	la	t0, __bss_start
	la	t1, __bss_end
1:	bgeu	t0, t1, 2f
	sw	zero, 0(t0)
	addi	t0, t0, 4
	j	1b
2:	call	main
	li	t0, 0x40000000		# status register
	li	t1, 3			# done | pass
	beqz	a0, 3f
	li	t1, 5			# done | fail
3:	sw	t1, 0(t0)
4:	j	4b

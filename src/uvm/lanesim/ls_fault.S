# ls_fault.S: a program of one illegal instruction, in place of the firmware, for ls_fault_test
# (src/uvm/README.md, Machine, J10). Built with the cpu's start code (src/components/cpu/sw/):
# it clears .bss, calls main, and main is the word 0, which is no RV32I instruction. The cpu
# traps and raises fault; done never rises.
	.section .text
	.globl	main
main:
	.word	0x00000000

# cpu_ram.S: the RAM with words, halves and bytes, up to its last word (cpu_ram_test).
#
# Assembly, so that nothing but this code touches the RAM: no stack is used, and the free part
# of the RAM runs from the end of the program (_end) to the last word (__ram_end - 4), stack
# included. The words come from a xorshift generator seeded from the mailbox (MBOX_SEED).
#
#   1  a word to every free word                      sw
#   2  every free word read back                      lw
#   3  each free word as two halves, high one first   sh, then lw, lh, lhu
#   4  each free word as four bytes, high one first   sb, then lw, lb, lbu
#   5  every word of the RAM read, program included   lw
#   6  the word after the RAM: unmapped, reads 0      lw (sets fault on purpose)
#
# The scoreboard checks every one of these accesses; the program also checks its own reads
# and returns 1 to 6, the phase that went wrong, or 0.

	# t1 = next xorshift32 value of t1; uses t2
	.macro	next
	slli	t2, t1, 13
	xor	t1, t1, t2
	srli	t2, t1, 17
	xor	t1, t1, t2
	slli	t2, t1, 5
	xor	t1, t1, t2
	.endm

	.text
	.globl	main
main:
	li	a7, 0x80000004		# MBOX_SEED
	lw	s1, 0(a7)
	bnez	s1, 0f
	li	s1, 0x2545f491
0:	la	s2, _end		# first free word
	addi	s2, s2, 3
	andi	s2, s2, -4
	la	s3, __ram_end		# one past the last word

	# 1: words
	li	a0, 1
	mv	t0, s2
	mv	t1, s1
1:	next
	sw	t1, 0(t0)
	addi	t0, t0, 4
	bltu	t0, s3, 1b

	# 2: read back
	li	a0, 2
	mv	t0, s2
	mv	t1, s1
2:	next
	lw	t3, 0(t0)
	bne	t3, t1, fail
	addi	t0, t0, 4
	bltu	t0, s3, 2b

	# 3: halves. The word becomes {low half of x, high half of x}.
	li	a0, 3
	mv	t0, s2
3:	next
	srli	t4, t1, 16		# high half of x
	sh	t4, 0(t0)
	sh	t1, 2(t0)
	slli	t5, t1, 16
	or	t5, t5, t4		# expected word
	lw	t3, 0(t0)
	bne	t3, t5, fail
	slli	t5, t4, 16
	srai	t5, t5, 16		# high half of x, sign-extended
	lh	t3, 0(t0)
	bne	t3, t5, fail
	slli	t5, t1, 16
	srli	t5, t5, 16		# low half of x, zero-extended
	lhu	t3, 2(t0)
	bne	t3, t5, fail
	addi	t0, t0, 4
	bltu	t0, s3, 3b

	# 4: bytes. The word becomes x with its bytes in reverse order.
	li	a0, 4
	mv	t0, s2
4:	next
	srli	t4, t1, 24
	sb	t4, 0(t0)
	srli	t4, t1, 16
	sb	t4, 1(t0)
	srli	t4, t1, 8
	sb	t4, 2(t0)
	sb	t1, 3(t0)
	# expected word: byte k of x goes to byte 3 - k
	slli	t5, t1, 24
	srli	t4, t1, 8
	andi	t4, t4, 0xff
	slli	t4, t4, 16
	or	t5, t5, t4
	srli	t4, t1, 16
	andi	t4, t4, 0xff
	slli	t4, t4, 8
	or	t5, t5, t4
	srli	t4, t1, 24
	or	t5, t5, t4
	lw	t3, 0(t0)
	bne	t3, t5, fail
	slli	t5, t1, 24
	srai	t5, t5, 24		# byte 0 of x, sign-extended, now at byte 3
	lb	t3, 3(t0)
	bne	t3, t5, fail
	srli	t5, t1, 24		# byte 3 of x, zero-extended, now at byte 0
	lbu	t3, 0(t0)
	bne	t3, t5, fail
	addi	t0, t0, 4
	bltu	t0, s3, 4b

	# 5: every word of the RAM
	li	a0, 5
	li	t0, 0
5:	lw	t3, 0(t0)
	addi	t0, t0, 4
	bltu	t0, s3, 5b

	# 6: the word after the RAM
	li	a0, 6
	lw	t3, 0(s3)
	bnez	t3, fail

	li	a0, 0
fail:
	li	t0, 0x40000004		# value: the phase that failed, or 0
	sw	a0, 0(t0)
	ret

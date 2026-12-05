#!/usr/bin/env python3
"""Copy a compiled program with one truth-table bit flipped, to prove the scoreboard notices.

    uvm/flip_bit.py build/acc/prog.hex build/acc/prog_fault.hex [--instr N] [--bit B]     (make fault-demo)

By default it flips bit 4 of the last LUT's table (the instruction just before EDGE). One wrong
bit in one instruction makes the tile compute a slightly different circuit than the RTL.
"""
import argparse
import sys

TT_LSB = 55          # the truth table sits in bits 70:55 of an instruction


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('src')
    ap.add_argument('dst')
    ap.add_argument('--instr', type=int, help='instruction to change (default: last LUT)')
    ap.add_argument('--bit', type=int, default=4, help='truth-table bit to flip, 0-15')
    args = ap.parse_args()
    words = open(args.src).read().split()
    n = args.instr if args.instr is not None else len(words) - 2
    w = int(words[n], 16)
    words[n] = f'{w ^ (1 << (TT_LSB + args.bit)):0{len(words[n])}x}'
    open(args.dst, 'w').write('\n'.join(words) + '\n')
    print(f'flip_bit: instruction {n}, table bit {args.bit}: {w >> TT_LSB & 0xFFFF:04x} -> '
          f'{int(words[n], 16) >> TT_LSB & 0xFFFF:04x}, written to {args.dst}')
    return 0


if __name__ == '__main__':
    sys.exit(main())

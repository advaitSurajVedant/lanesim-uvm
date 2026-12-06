#!/usr/bin/env python3
"""Copy a split design's output folder with one exchange entry changed, to prove the design-level
scoreboard notices.

    src/uvm/system_cluster/flip_entry.py build/acc3 build/acc3_fault [--entry N]      (make fault-demo)

An entry is 32 bits in xchg.hex: src_tile 29:26, src_row 25:15, dst_tile 14:11, dst_row 10:0.
By default it flips bit 0 of the dst_row address of entry 0: the flip-flop value lands in the
mailbox's neighbour row, so the reading tile works on a stale or wrong value.
"""
import argparse
import shutil
import sys


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('src')
    ap.add_argument('dst')
    ap.add_argument('--entry', type=int, default=0, help='entry to change (default 0)')
    ap.add_argument('--bit', type=int, default=0, help='bit of the entry to flip, 0-29 (default 0)')
    args = ap.parse_args()
    shutil.rmtree(args.dst, ignore_errors=True)
    shutil.copytree(args.src, args.dst)
    path = f'{args.dst}/xchg.hex'
    words = open(path).read().split()
    if not 0 <= args.entry < len(words):
        print(f'flip_entry: {path} has {len(words)} entries, no entry {args.entry}')
        return 1
    w = int(words[args.entry], 16)
    words[args.entry] = f'{w ^ (1 << args.bit):08x}'
    open(path, 'w').write('\n'.join(words) + '\n')
    print(f'flip_entry: entry {args.entry}, bit {args.bit}: {w:08x} -> {words[args.entry]}, '
          f'written to {path}')
    return 0


if __name__ == '__main__':
    sys.exit(main())

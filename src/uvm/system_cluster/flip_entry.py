#!/usr/bin/env python3
"""Copy a split design's output folder with one exchange entry changed, to prove the design-level
scoreboard notices.

    src/uvm/system_cluster/flip_entry.py build/acc3 build/acc3_fault [--entry N]      (make fault-demo)
    src/uvm/system_cluster/flip_entry.py build/acc2 build/ls_fault_image/acc2 --image (make ls-fault-image)

An entry is 32 bits in xchg.hex: src_tile 29:26, src_row 25:15, dst_tile 14:11, dst_row 10:0.
By default it flips bit 0 of the dst_row address of entry 0: the flip-flop value lands in the
mailbox's neighbour row, so the reading tile works on a stale or wrong value.

With --image the same entry is changed in image.hex too, and the image's sum is made right
again, so the firmware takes the image and the machine runs it (src/uvm/README.md, Machine).
In the image an entry is 2 words, its source word then its destination word, each the row field
in 15:0 and the tile in 25:16 (src/components/compiler/README.md, The image), so a bit of the
30-bit entry lands in one of the two words.
"""
import argparse
import shutil
import sys

# xchg.hex: (lowest bit, bits) of each field of a 30-bit entry (cluster_pkg::xchg_entry_t).
ENTRY_FIELDS = {'src_tile': (26, 4), 'src_row': (15, 11), 'dst_tile': (11, 4), 'dst_row': (0, 11)}
# image.hex: the word of the entry each field is in (0 source, 1 destination) and its lowest bit
# there: row field in 15:0, tile in 25:16.
IMAGE_FIELDS = {'src_tile': (0, 16), 'src_row': (0, 0), 'dst_tile': (1, 16), 'dst_row': (1, 0)}
SIZES_TILES_MASK = 0x7FF     # the tiles in bits 10:0 of the image's sizes word


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('src')
    ap.add_argument('dst')
    ap.add_argument('--entry', type=int, default=0, help='entry to change (default 0)')
    ap.add_argument('--bit', type=int, default=0, help='bit of the entry to flip, 0-29 (default 0)')
    ap.add_argument('--image', action='store_true', help='change image.hex too, and its sum')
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
    if args.image:
        return flip_image(f'{args.dst}/image.hex', args.entry, args.bit)
    return 0


def flip_image(path, entry, bit):
    """Flip the bit of the entry in the image's exchange section (in its source or its destination
    word) and write the sum again
    (src/components/compiler/README.md, The image; the sum of src/fw/README.md)."""
    w = [int(x, 16) for x in open(path).read().split()]
    k = 2
    for _ in range(w[1] & SIZES_TILES_MASK):   # per tile: count, 3 words per instruction, ff_base
        k += 1 + 3 * w[k] + 1
    if not 0 <= entry < w[k]:
        print(f'flip_entry: {path} has {w[k]} exchange entries, no entry {entry}')
        return 1
    for name, (lo, n) in ENTRY_FIELDS.items():
        if lo <= bit < lo + n:
            half, at = IMAGE_FIELDS[name]
            break
    p = k + 1 + 2 * entry + half
    old = w[p]
    w[p] ^= 1 << (at + bit - lo)
    s = 0
    for x in w[:-1]:
        s = (((s << 5) & 0xFFFFFFFF) + (s >> 27) + x) & 0xFFFFFFFF
    w[-1] = s
    open(path, 'w').write(''.join(f'{x:08x}\n' for x in w))
    print(f'flip_entry: image word {p} (entry {entry}): {old:08x} -> {w[p]:08x}, sum {s:08x}, written to {path}')
    return 0


if __name__ == '__main__':
    sys.exit(main())

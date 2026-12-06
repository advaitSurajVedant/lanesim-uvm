#!/usr/bin/env python3
"""Draw pipeline.svg (beside this file): the tile's pipeline, stage by stage.

    python3 src/components/tile/docs/img/pipeline.py        (tools/draw.py --all runs it too)

Ten stage columns separated by register bars; RAMs straddle the bar in front of the stage that
holds their output. Orange: forwarding from WB and the two results behind it, for the distances
MIN_DIST to 5 (the default keeps 4 and 5; MIN_DIST = 1 has every path drawn). Green: the write of
WB's result into its memory bank. The structure follows src/components/tile/rtl/; the colors are the ones every
diagram uses (tools/draw.py). tools/draw.py cannot draw stage columns, so this figure has its own
script.
"""
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve()
sys.path.insert(0, str(HERE.parents[5] / 'tools'))
from draw import ARROWS, COLORS, FONT                     # noqa: E402  (the shared palette)

STAGES = ['PC', 'IF1', 'IF2', 'DEC1', 'DEC2', 'RD1', 'RD2', 'OP', 'EX', 'WB']
MODULES = [('tile_fetch', 0, 3), ('tile_decode', 3, 5), ('tile_read', 5, 8), ('tile_execute', 8, 10)]
BARS = ['pc', 'program RAM\narray', 'program RAM\nout reg', 'dec1_*', 'dec2_*', 'bank RAM\narrays',
        'bank RAM\nout regs', 'op_*', 'wb_*']
X0, CW, TOP, BOT = 30, 142, 70, 560
SHIFT = 34                                                # room above the stages for the modules
ORANGE, GREEN, BLUE = ARROWS['forward'][0], ARROWS['write'][0], COLORS['memory'][1]


def x(i):
    return X0 + i * CW


def box(s, bx, by, w, h, title, lines=(), fill='#fff', stroke='#343a40', fs=11):
    s.append(f'<rect x="{bx}" y="{by}" width="{w}" height="{h}" rx="4" fill="{fill}" stroke="{stroke}"/>')
    s.append(f'<text x="{bx + w / 2}" y="{by + 16}" text-anchor="middle" font-weight="bold" '
             f'font-size="12">{title}</text>')
    for k, t in enumerate(lines):
        s.append(f'<text x="{bx + w / 2}" y="{by + 31 + 13 * k}" text-anchor="middle" '
                 f'font-size="{fs}">{t}</text>')


def arrow(s, pts, color='#333', marker='arr', dash=False, width=1.4):
    d = 'M' + ' L'.join(f'{a},{b}' for a, b in pts)
    extra = ' stroke-dasharray="5 3"' if dash else ''
    s.append(f'<path d="{d}" stroke="{color}" stroke-width="{width}" fill="none"{extra} '
             f'marker-end="url(#{marker})"/>')


def draw(out):
    W, H = x(len(STAGES)) + 30, 700
    s = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H + SHIFT}" width="{W}" '
         f'height="{H + SHIFT}" font-family="{FONT}" font-size="12">',
         '<title>tile: 10 stages, 4 memory banks, forwarding of distances MIN_DIST to 5</title>',
         '<defs>']
    for mid, col in (('arr', '#333'), ('arrO', ORANGE), ('arrG', GREEN)):
        s.append(f'<marker id="{mid}" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" '
                 f'markerHeight="7" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" '
                 f'fill="{col}"/></marker>')
    s.append('</defs>')
    s.append(f'<rect width="{W}" height="{H + SHIFT}" fill="#fff"/>')
    s.append(f'<text x="{X0}" y="24" font-size="16" font-weight="bold">tile</text>')
    s.append(f'<text x="{X0 + 44}" y="24" font-size="12" fill="#495057">one instruction per clock; '
             'every RAM access has a stage, and so does its output register; the only loop from one '
             'result to the next is WB to EX</text>')
    # which module holds which stages
    for name, a, b in MODULES:
        s.append(f'<path d="M{x(a) + 8},66 L{x(a) + 8},60 L{x(b) - 8},60 L{x(b) - 8},66" fill="none" '
                 'stroke="#868e96"/>')
        s.append(f'<text x="{(x(a) + x(b)) / 2}" y="54" text-anchor="middle" font-size="12" '
                 f'fill="#495057">{name}</text>')
    s.append(f'<g transform="translate(0,{SHIFT})">')

    # stage bands, names, register bars
    for i, st in enumerate(STAGES):
        if i % 2 == 0:
            s.append(f'<rect x="{x(i)}" y="{TOP}" width="{CW}" height="{BOT - TOP}" fill="#f8f9fa"/>')
        s.append(f'<text x="{x(i) + CW / 2}" y="{TOP - 14}" text-anchor="middle" font-weight="bold" '
                 f'font-size="15">{st}</text>')
    for i, lab in enumerate(BARS):
        bx = x(i + 1) - 4
        s.append(f'<rect x="{bx}" y="{TOP}" width="8" height="{BOT - TOP}" fill="#adb5bd"/>')
        for k, t in enumerate(lab.split('\n')):
            s.append(f'<text x="{bx + 4}" y="{BOT + 16 + 13 * k}" text-anchor="middle" font-size="10" '
                     f'fill="#495057">{t}</text>')

    # PC
    box(s, x(0) + 14, 110, 76, 50, 'pc', ['pc_last'], fill='#e9ecef')
    s.append(f'<circle cx="{x(0) + 52}" cy="205" r="14" fill="#fff" stroke="#343a40"/>')
    s.append(f'<text x="{x(0) + 52}" y="209" text-anchor="middle">+1</text>')
    arrow(s, [(x(0) + 52, 160), (x(0) + 52, 191)])
    arrow(s, [(x(0) + 38, 205), (x(0) + 6, 205), (x(0) + 6, 135), (x(0) + 14, 135)])
    # program SRAM straddles PC | IF1, output reg on IF1 | IF2
    box(s, x(1) - 40, 96, 104, 82, 'program RAM', ['1,024 x 75', 'access: IF1'], fill='#d0ebff', stroke=BLUE)
    arrow(s, [(x(0) + 90, 135), (x(1) - 40, 135)])
    arrow(s, [(x(1) + 64, 135), (x(2) - 4, 135)])
    # IF2 decode
    box(s, x(2) + 12, 100, 118, 76, 'decode', ['opcode; EDGE or', 'last word: stop', 'fetch, squash'],
        fill='#e7f5ff')
    arrow(s, [(x(2) + 4, 135), (x(2) + 12, 135)])
    arrow(s, [(x(2) + 70, 100), (x(2) + 70, 84), (x(0) + 70, 84), (x(0) + 70, 110)], dash=True)
    s.append(f'<text x="{x(1) + 50}" y="80" text-anchor="middle" font-size="10" fill="#495057">'
             'kill: stop fetching</text>')
    arrow(s, [(x(2) + 130, 135), (x(3) - 4, 135)])
    # DEC1: tables
    box(s, x(3) + 10, 96, 122, 98, 'row to address 1', ['ff_base tables', '3 x 32 bits,', '32-to-1 lookups',
                                                         'for 5 row fields'], fill='#d0ebff')
    box(s, x(3) + 10, 214, 122, 56, 'bank check', ['source k in', 'bank k? no: error'], fill='#fff0f6',
        stroke='#a61e4d')
    arrow(s, [(x(3) + 132, 135), (x(4) - 4, 135)])
    # DEC2: flip
    box(s, x(4) + 4, 96, 90, 98, 'address 2', ['flip addr[0]', 'of flip-flop', 'rows; bank =', 'addr[2:1]'],
        fill='#d0ebff')
    # bank SRAMs straddle DEC2 | RD1, out regs RD1 | RD2
    bus = x(4) + 106
    s.append(f'<path d="M{x(4) + 94},145 L{bus},145 L{bus},{92 + 3 * 88 + 36}" stroke="#333" fill="none"/>')
    for b in range(4):
        by = 92 + b * 88
        box(s, x(5) - 26, by, 92, 72, f'bank {b}', ['256 x 64', f'source {b}'], fill='#a5d8ff',
            stroke=BLUE)
        arrow(s, [(bus, by + 36), (x(5) - 26, by + 36)])
        arrow(s, [(x(5) + 66, by + 36), (x(6) - 4, by + 36)])
    # RD2: 4:1 muxes
    for b in range(4):
        by = 92 + b * 88
        s.append(f'<path d="M{x(6) + 22},{by + 6} L{x(6) + 52},{by + 18} L{x(6) + 52},{by + 54} '
                 f'L{x(6) + 22},{by + 66} z" fill="#ffe8cc" stroke="{ORANGE}"/>')
        s.append(f'<text x="{x(6) + 37}" y="{by + 40}" text-anchor="middle" font-size="10">4:1</text>')
        arrow(s, [(x(6) + 4, by + 36), (x(6) + 22, by + 36)])
        arrow(s, [(x(6) + 52, by + 36), (x(7) - 4, by + 36)])
        # OP 2:1
        s.append(f'<path d="M{x(7) + 30},{by + 14} L{x(7) + 52},{by + 22} L{x(7) + 52},{by + 50} '
                 f'L{x(7) + 30},{by + 58} z" fill="#ffe8cc" stroke="{ORANGE}"/>')
        arrow(s, [(x(7) + 4, by + 36), (x(7) + 30, by + 36)])
        arrow(s, [(x(7) + 52, by + 36), (x(8) - 4, by + 36)])
        # EX 2:1
        s.append(f'<path d="M{x(8) + 12},{by + 14} L{x(8) + 34},{by + 22} L{x(8) + 34},{by + 50} '
                 f'L{x(8) + 12},{by + 58} z" fill="#ffe8cc" stroke="{ORANGE}"/>')
        arrow(s, [(x(8) + 4, by + 36), (x(8) + 12, by + 36)])
        arrow(s, [(x(8) + 34, by + 36), (x(8) + 56, by + 36)])
    s.append(f'<text x="{x(6) + 95}" y="88" text-anchor="middle" font-size="10" fill="{ORANGE}">'
             'd = 3, 4, 5</text>')
    s.append(f'<text x="{x(7) + 70}" y="88" text-anchor="middle" font-size="10" fill="{ORANGE}">'
             'd = 2</text>')
    s.append(f'<text x="{x(8) + 24}" y="88" text-anchor="middle" font-size="10" fill="{ORANGE}">'
             'd = 1</text>')
    # EX: lane bank
    box(s, x(8) + 56, 110, 80, 300, 'lanes', ['64 x', '16-to-1', 'mux', '', 'truth table', 'in 4 copies,',
                                             '16 lanes', 'each'], fill='#fff4e6', stroke='#e67700')
    arrow(s, [(x(8) + 136, 260), (x(9) + 14, 260)])
    # WB
    box(s, x(9) + 14, 220, 112, 80, 'wb_y', ['the result', 'wb1_y, wb2_y:', 'the 2 before it'],
        fill='#d3f9d8', stroke=GREEN)
    # forwarding bus (orange) along the bottom, up to each stage
    yb = 470
    arrow(s, [(x(9) + 70, 300), (x(9) + 70, yb)], color=ORANGE, marker='arrO', width=2)
    s.append(f'<path d="M{x(9) + 70},{yb} L{x(6) + 37},{yb}" stroke="{ORANGE}" stroke-width="2" fill="none"/>')
    for xx, top in ((x(8) + 23, 92 + 3 * 88 + 58), (x(7) + 41, 92 + 3 * 88 + 56),
                    (x(6) + 37, 92 + 3 * 88 + 66)):
        arrow(s, [(xx, yb), (xx, top + 2)], color=ORANGE, marker='arrO', width=2)
    s.append(f'<text x="{x(7) + 70}" y="{yb + 16}" text-anchor="middle" font-size="11" fill="{ORANGE}">'
             'forwarding of d = MIN_DIST to 5. Default MIN_DIST = 4: wb1_y, wb2_y to RD2. '
             'MIN_DIST = 1 adds wb_y to RD2, OP and EX</text>')
    # write path (green) to the banks
    yw = 520
    arrow(s, [(x(9) + 110, 300), (x(9) + 110, yw), (x(5) + 10, yw), (x(5) + 10, 92 + 3 * 88 + 74)],
          color=GREEN, marker='arrG', width=2)
    s.append(f'<text x="{x(7) + 40}" y="{yw - 6}" text-anchor="middle" font-size="11" fill="{GREEN}">'
             'write y into bank dst[2:1] (one write port per bank)</text>')
    # compares note
    s.append(f'<text x="{X0}" y="{H - 66}" font-size="12" fill="#343a40">Every forwarding mux has a '
             'registered select: the row compares are made one stage earlier, in RD1, RD2 and OP. '
             'Below MIN_DIST a compare that hits sets error.</text>')
    s.append(f'<text x="{X0}" y="{H - 46}" font-size="12" fill="#343a40">State memory: 4 memory '
             'banks x 256 rows x 64 lanes = 64 Kbit. Rows 0-7 are a 0 and a 1 for each bank.</text>')
    s.append(f'<text x="{X0}" y="{H - 26}" font-size="12" fill="#343a40">Host port (not drawn): '
             'while idle, every bank reads the host row and the answer is picked by bank, 2 clocks '
             'after row_re; writes go to the row\'s bank.</text>')
    s.append('</g>')
    s.append('</svg>')
    out.write_text('\n'.join(s) + '\n')
    print(f'draw: {out}')


if __name__ == '__main__':
    draw(HERE.with_suffix('.svg'))

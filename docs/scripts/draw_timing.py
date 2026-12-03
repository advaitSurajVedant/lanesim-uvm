#!/usr/bin/env python3
"""Draw the pipeline timing figures: a short program going through the pipeline, clock by clock.

    python3 docs/scripts/draw_timing.py              # docs/img/v1_timing.svg
    python3 docs/scripts/draw_timing.py --tile v2    # docs/img/v2_timing.svg

Rows are instructions in issue order, columns are clocks after start. Each cell names the stage
the instruction is in. Arrows show where each read of row 20 gets its value: forwarded from WB or
the writes just behind it, or from the RAM. The stage timing is the one in
rtl/lanesim_tile_v1.sv and rtl/lanesim_tile_v2.sv; uvm/sva/tile_v1_sva.sv and uvm/sva/tile_v2_sva.sv check
the run length.
"""
import argparse

FILL = {'PC': '#e9ecef', 'IF': '#e7f5ff', 'IF1': '#e7f5ff', 'IF2': '#e7f5ff', 'DEC': '#d0ebff',
        'DEC1': '#d0ebff', 'DEC2': '#d0ebff', 'RD': '#a5d8ff', 'RD1': '#a5d8ff', 'RD2': '#a5d8ff',
        'OP': '#ffe8cc', 'EX': '#fff4e6', 'WB': '#d3f9d8'}

TILES = {
    'v1': {
        'stages': ['PC', 'IF', 'DEC', 'RD', 'EX', 'WB'],
        # (label, what it does, distance back to the write of row 20 it reads, or None)
        'program': [
            ('0  LUT', 'writes row 20', None),
            ('1  LUT', 'reads row 20, d = 1', 1),
            ('2  NOP', '', None),
            ('3  LUT', 'reads row 20, d = 3', 3),
            ('4  LUT', 'reads row 20, d = 4', 4),
            ('5  EDGE', 'flips the bank in WB', None),
        ],
        # distance -> (stage that picks the value up, where from, how many clocks after WB)
        'source': {1: ('EX', 'bypass from WB', 0), 2: ('EX', 'bypass from WB+1', 1),
                   3: ('EX', 'bypass from WB+2', 2)},
        'read': 'DEC',             # the stage whose clock edge latches the RAM read address
        'notes': [
            '6 instructions issue on clocks 1-6, one per clock. The tile is busy for 6 + 5 = 11 '
            'clocks: the 5 stages behind PC drain after EDGE issues.',
            'Instruction 0 writes row 20 at the end of its WB (clock 6). Instruction 1 needs it in '
            'EX on clock 6, so it takes it straight from the WB register;',
            'instruction 3 (3 slots later) needs it on clock 8, when it sits in the second history '
            'register (WB+2); instruction 4 reads the RAM at the end of clock 7,',
            'one clock after the write landed. Without the bypass, instructions 1 and 3 would read '
            'the old row 20, and tile_v1_sva flags exactly that.',
        ],
    },
    'v2': {
        'stages': ['PC', 'IF1', 'IF2', 'DEC1', 'DEC2', 'RD1', 'RD2', 'OP', 'EX', 'WB'],
        'program': [
            ('0  LUT', 'writes row 20', None),
            ('1  LUT', 'reads row 20, d = 1', 1),
            ('2  LUT', 'reads row 20, d = 2', 2),
            ('3  NOP', '', None),
            ('4  LUT', 'reads row 20, d = 4', 4),
            ('5  NOP', '', None),
            ('6  LUT', 'reads row 20, d = 6', 6),
            ('7  EDGE', 'flips the bank in WB', None),
        ],
        'source': {1: ('EX', 'forwarded in EX, from WB', 0), 2: ('OP', 'in OP, from WB', 0),
                   3: ('RD2', 'in RD2, from WB', 0), 4: ('RD2', 'in RD2, from WB+1', 1),
                   5: ('RD2', 'in RD2, from WB+2', 2)},
        'read': 'DEC2',
        'notes': [
            '8 instructions issue on clocks 1-8. The tile is busy for 8 + 9 = 17 clocks: the 9 '
            'stages behind PC drain after EDGE issues.',
            'Instruction 0 writes row 20 at the end of its WB (clock 10). Each reader picks the '
            'value up in the first stage it passes while the value is in WB or just behind it:',
            'instruction 1 in EX, 2 in OP, 4 in RD2 (from WB+1). Instruction 6 latches its RAM '
            'address at the end of clock 11, after the write, so it reads the RAM.',
            'Later stages see younger writes, so a later pick-up overrides an earlier one and '
            'the youngest write wins. tile_v2_sva flags any read a missing path would get wrong.',
        ],
    },
}

CW, RH, X0, Y0 = 62, 60, 250, 90          # cell width, row height, grid origin
CH = 36                                   # cell height (the rest of the row is room for arrows)


def svg(out, tile):
    T = TILES[tile]
    STAGES, PROGRAM, SOURCE = T['stages'], T['program'], T['source']
    wb = len(STAGES) - 1
    n_clk = len(PROGRAM) + len(STAGES) + 1
    W = X0 + n_clk * CW + 30
    H = Y0 + len(PROGRAM) * RH + 110
    s = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" '
         'font-family="Helvetica, Arial, sans-serif" font-size="13">',
         f'<title>{tile} pipeline timing: forwarding distances and the EDGE drain</title>',
         '<defs><marker id="a" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" '
         'orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="#d9480f"/></marker>'
         '<marker id="g" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" '
         'orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="#2b8a3e"/></marker></defs>',
         f'<rect width="{W}" height="{H}" fill="#fff"/>',
         f'<text x="{X0}" y="30" font-size="15" font-weight="bold">Clocks after start</text>']
    for c in range(n_clk):
        s.append(f'<text x="{X0 + c * CW + CW / 2}" y="{Y0 - 14}" text-anchor="middle" '
                 f'fill="#495057">{c + 1}</text>')
    for r, (label, what, _) in enumerate(PROGRAM):
        y = Y0 + r * RH
        s.append(f'<text x="20" y="{y + 15}" font-weight="bold">{label}</text>')
        s.append(f'<text x="20" y="{y + 31}" font-size="11" fill="#495057">{what}</text>')
        for k, st in enumerate(STAGES):
            x = X0 + (r + k) * CW
            s.append(f'<rect x="{x + 2}" y="{y}" width="{CW - 4}" height="{CH}" rx="4" '
                     f'fill="{FILL[st]}" stroke="#868e96"/>')
            s.append(f'<text x="{x + CW / 2}" y="{y + CH / 2 + 5}" text-anchor="middle">{st}</text>')
    # where each read of row 20 gets its value
    wb_clk = wb                                      # instruction 0 is in WB in this column
    wb_x, wb_y = X0 + wb_clk * CW + CW / 2, Y0 + CH
    for r, (_, _, d) in enumerate(PROGRAM):
        if d is None:
            continue
        y = Y0 + r * RH
        label_x = X0 + (r + len(STAGES)) * CW + 8     # just after the row's WB cell
        if d in SOURCE:                              # value is forwarded
            stage, text, _ = SOURCE[d]
            ex_x = X0 + (r + STAGES.index(stage)) * CW + CW / 2
            s.append(f'<path d="M{wb_x},{wb_y + 2} L{ex_x},{y - 3}" stroke="#d9480f" stroke-width="2" '
                     'fill="none" marker-end="url(#a)"/>')
            s.append(f'<text x="{label_x}" y="{y + CH / 2 + 4}" font-size="12" fill="#d9480f">'
                     f'{text}</text>')
        else:                                        # value is in the RAM before the read
            dec_x = X0 + (r + STAGES.index(T['read'])) * CW + CW / 2
            s.append(f'<path d="M{wb_x + 12},{wb_y + 2} L{dec_x},{y - 3}" stroke="#2b8a3e" '
                     'stroke-width="2" fill="none" stroke-dasharray="5 3" marker-end="url(#g)"/>')
            s.append(f'<text x="{label_x}" y="{y + CH / 2 + 4}" font-size="12" fill="#2b8a3e">'
                     'from the RAM</text>')
    # end of run
    edge_r = len(PROGRAM) - 1
    done_x = X0 + (edge_r + len(STAGES)) * CW
    yb = Y0 + len(PROGRAM) * RH - 10
    s.append(f'<rect x="{done_x + 2}" y="{Y0 + edge_r * RH}" width="{CW - 4}" height="{CH}" '
             'rx="4" fill="#fff" stroke="#5f3dc4" stroke-dasharray="4 3"/>')
    s.append(f'<text x="{done_x + CW / 2}" y="{Y0 + edge_r * RH + CH / 2 + 5}" text-anchor="middle" '
             'fill="#5f3dc4">done</text>')
    for i, line in enumerate(T['notes']):
        s.append(f'<text x="20" y="{yb + 30 + 20 * i}" fill="#343a40">{line}</text>')
    s.append('</svg>')
    with open(out, 'w') as f:
        f.write('\n'.join(s) + '\n')


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--tile', default='v1', choices=sorted(TILES))
    ap.add_argument('--out')
    a = ap.parse_args()
    svg(a.out or f'docs/img/{a.tile}_timing.svg', a.tile)

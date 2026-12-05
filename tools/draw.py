#!/usr/bin/env python3
"""draw.py: draw a block diagram from a short text description, always in the same style.

    tools/draw.py <diagram.toml> ...     writes <diagram>.svg beside each description
    tools/draw.py --all                  every figure in the repository (see below)

A description places blocks on a grid and joins them with arrows. The colors are not chosen in
the description: a block or arrow has a `kind`, and each kind has one color everywhere (COLORS
and ARROWS below). The SVG is committed beside the description, so a README shows it directly
and a change to a diagram is a readable diff of its .toml file.

Every figure lives in a docs/img/ folder as <name>.svg with its source beside it: <name>.toml
(drawn here) or, for a figure this tool cannot draw, <name>.py (a script that writes <name>.svg
and takes its colors from this file). --all draws both kinds.

    title = "tile: host port"            # optional, drawn at the top
    grid  = [170, 100]                   # optional: cell width and height in pixels

    [[block]]
    id    = "fetch"                      # name used by arrows
    at    = [0, 1]                       # column, row of its top-left cell (fractions allowed)
    size  = [1, 1]                       # optional: cells wide, cells high
    kind  = "logic"                      # see COLORS
    title = "tile_fetch"
    text  = ["PC, IF1, IF2"]             # optional lines under the title
    state = "planned"                    # optional: dashed outline, for components not built yet

    [[arrow]]
    from  = "fetch"                      # "id", "id.e" (side n, e, s, w) or "id.e@0.3" (place
    to    = "decode"                     #  along that side, 0 = top or left, 1 = bottom or right)
    kind  = "data"                       # see ARROWS
    label = "instruction"                # optional; a list gives several lines
    both  = true                         # optional: arrow heads at both ends
    via   = ["y=2.5", "x=3"]             # optional corners: move to that grid row, then column
    state = "planned"                    # optional: dashed, for connections not built yet

    [[group]]                            # optional: an outline around several cells
    id    = "tile"                       # optional: lets arrows start or end on the outline
    at    = [0, 0]
    size  = [4, 2]
    label = "tile"
    kind  = "logic"

    [[note]]                             # optional: plain text
    at    = [0, 3]
    text  = ["one line", "another"]

An arrow between two facing sides is drawn straight when the blocks overlap; give "@frac" on
one end to choose where. Needs Python 3.11 or newer (tomllib). No other dependencies.
"""
import argparse
import pathlib
import subprocess
import sys
import tomllib
from xml.sax.saxutils import escape

FONT = 'Helvetica, Arial, sans-serif'

# kind: (fill, outline, name in the legend). One meaning per color, in every diagram.
COLORS = {
    'logic':    ('#ffffff', '#343a40', 'logic (RTL)'),
    'memory':   ('#d0ebff', '#1864ab', 'memory'),
    'control':  ('#e9ecef', '#495057', 'control and status'),
    'forward':  ('#ffe8cc', '#d9480f', 'forwarding'),
    'result':   ('#d3f9d8', '#2b8a3e', 'result'),
    'check':    ('#fff0f6', '#a61e4d', 'check'),
    'software': ('#e5dbff', '#5f3dc4', 'software'),
    'testbench': ('#e6fcf5', '#087f5b', 'testbench'),
    'file':     ('#fff9db', '#e67700', 'file'),
    'external': ('#f8f9fa', '#868e96', 'outside this component'),
}
# kind: (color, dashed, name in the legend)
ARROWS = {
    'data':    ('#343a40', False, 'data'),
    'control': ('#868e96', True,  'control'),
    'forward': ('#d9480f', False, 'forwarding'),
    'write':   ('#2b8a3e', False, 'write'),
    'host':    ('#1864ab', False, 'host port'),
}
X0, Y0 = 20, 16               # margin around the grid


class Diagram:
    def __init__(self, spec):
        self.spec = spec
        self.gw, self.gh = spec.get('grid', [170, 100])
        self.padx, self.pady = spec.get('pad', [20, 18])
        self.top = Y0 + (34 if spec.get('title') else 0)
        self.blocks = {b['id']: b for b in spec.get('block', [])}
        self.groups = {g['id']: g for g in spec.get('group', []) if 'id' in g}
        self.out = []
        self.used_blocks, self.used_arrows, self.planned = [], [], False

    # ---- geometry ---------------------------------------------------------------------------
    def px(self, c, r):
        return X0 + c * self.gw, self.top + r * self.gh

    def rect(self, b):
        w, h = b.get('size', [1, 1])
        x, y = self.px(*b['at'])
        return x + self.padx, y + self.pady, w * self.gw - 2 * self.padx, h * self.gh - 2 * self.pady

    def group_rect(self, g):
        x, y = self.px(*g['at'])
        return x + 6, y + 6, g['size'][0] * self.gw - 12, g['size'][1] * self.gh - 12

    def box(self, name, end):
        if name in self.blocks:
            return self.rect(self.blocks[name])
        if name in self.groups:
            return self.group_rect(self.groups[name])
        sys.exit(f'arrow end "{end}": no block or group with id "{name}"')

    def anchor(self, end, other):
        """An arrow end "id", "id.side" or "id.side@frac" -> x, y, side, fixed, (low, high).

        fixed: the place along the side was given. (low, high): the extent of that side."""
        name, _, rest = end.partition('.')
        side, _, frac = rest.partition('@')
        x, y, w, h = self.box(name, end)
        if not side:                                  # the side that faces the other block
            ox, oy, ow, oh = self.box(other.partition('.')[0], other)
            dx, dy = (ox + ow / 2) - (x + w / 2), (oy + oh / 2) - (y + h / 2)
            over_x = min(x + w, ox + ow) - max(x, ox) > 0
            over_y = min(y + h, oy + oh) - max(y, oy) > 0
            if over_x != over_y:
                horizontal = over_y
            else:
                horizontal = abs(dx) >= abs(dy)
            side = ('e' if dx > 0 else 'w') if horizontal else ('s' if dy > 0 else 'n')
        f = float(frac) if frac else 0.5
        px, py = {'n': (x + f * w, y), 's': (x + f * w, y + h),
                  'w': (x, y + f * h), 'e': (x + w, y + f * h)}[side]
        return px, py, side, bool(frac), ((y, y + h) if side in 'ew' else (x, x + w))

    @staticmethod
    def line_up(a, a_fixed, a_ext, b, b_fixed, b_ext, margin=8):
        """Two ends on facing sides: put them on one line if the sides overlap."""
        if a_fixed and b_fixed:
            return a, b
        if a_fixed:
            return (a, a) if b_ext[0] + margin <= a <= b_ext[1] - margin else (a, b)
        if b_fixed:
            return (b, b) if a_ext[0] + margin <= b <= a_ext[1] - margin else (a, b)
        low, high = max(a_ext[0], b_ext[0]), min(a_ext[1], b_ext[1])
        if high - low >= 2 * margin:
            return (low + high) / 2, (low + high) / 2
        return a, b

    def route(self, a):
        x0, y0, s0, f0, e0 = self.anchor(a['from'], a['to'])
        x1, y1, s1, f1, e1 = self.anchor(a['to'], a['from'])
        if 'via' not in a:
            if s0 in 'ew' and s1 in 'ew':
                y0, y1 = self.line_up(y0, f0, e0, y1, f1, e1)
            elif s0 in 'ns' and s1 in 'ns':
                x0, x1 = self.line_up(x0, f0, e0, x1, f1, e1)
        pts = [(x0, y0)]
        for step in a.get('via', []):                 # "x=2.5" or "y=1": one straight move each
            axis, _, value = step.partition('=')
            gx, gy = self.px(float(value), float(value))
            pts.append((gx, pts[-1][1]) if axis.strip() == 'x' else (pts[-1][0], gy))
        cx, cy = pts[-1]
        horizontal_end = s1 in 'ew'
        if abs(cx - x1) < 0.5 or abs(cy - y1) < 0.5:
            pass                                      # already in line with the end
        elif 'via' in a or (s0 in 'ew') != horizontal_end:
            pts.append((cx, y1) if horizontal_end else (x1, cy))
        elif horizontal_end:                          # e/w to e/w: step in the middle
            mx = (cx + x1) / 2
            pts += [(mx, cy), (mx, y1)]
        else:                                         # n/s to n/s
            my = (cy + y1) / 2
            pts += [(cx, my), (x1, my)]
        pts.append((x1, y1))
        return pts

    # ---- drawing ----------------------------------------------------------------------------
    def text(self, x, y, s, size=11.5, anchor='middle', weight='normal', fill='#212529',
             halo=False, style=''):
        extra = ' paint-order="stroke" stroke="#fff" stroke-width="4"' if halo else ''
        extra += f' font-style="{style}"' if style else ''
        self.out.append(f'<text x="{x:.1f}" y="{y:.1f}" font-size="{size}" text-anchor="{anchor}" '
                        f'font-weight="{weight}" fill="{fill}"{extra}>{escape(str(s))}</text>')

    def draw_group(self, g):
        x, y, w, h = self.group_rect(g)
        fill, stroke, _ = COLORS[g.get('kind', 'external')]
        self.out.append(f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="8" '
                        f'fill="{fill}" fill-opacity="0.35" stroke="{stroke}" stroke-dasharray="2 3"/>')
        if g.get('label'):
            self.text(x + 10, y + 17, g['label'], size=12, anchor='start', weight='bold', fill=stroke)

    def draw_block(self, b):
        kind = b.get('kind', 'logic')
        if kind not in COLORS:
            sys.exit(f'block "{b["id"]}": unknown kind "{kind}" (one of {", ".join(COLORS)})')
        if kind not in self.used_blocks:
            self.used_blocks.append(kind)
        fill, stroke, _ = COLORS[kind]
        x, y, w, h = self.rect(b)
        planned = b.get('state') == 'planned'
        self.planned |= planned
        dash = ' stroke-dasharray="5 3"' if planned else ''
        self.out.append(f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="5" '
                        f'fill="{fill}" stroke="{stroke}" stroke-width="1.4"{dash}/>')
        lines = list(b.get('text', []))
        ty = y + h / 2 - (16 + 14 * len(lines)) / 2 + 13
        self.text(x + w / 2, ty, b.get('title', b['id']), size=13, weight='bold')
        for k, line in enumerate(lines):
            self.text(x + w / 2, ty + 16 + 14 * k, line, fill='#343a40')

    def draw_arrow(self, a):
        kind = a.get('kind', 'data')
        if kind not in ARROWS:
            sys.exit(f'arrow {a["from"]} -> {a["to"]}: unknown kind "{kind}" (one of {", ".join(ARROWS)})')
        if kind not in self.used_arrows:
            self.used_arrows.append(kind)
        color, dashed, _ = ARROWS[kind]
        pts = self.route(a)
        d = 'M' + ' L'.join(f'{x:.1f},{y:.1f}' for x, y in pts)
        planned = a.get('state') == 'planned'
        self.planned |= planned
        extra = ' stroke-dasharray="5 3"' if planned else ' stroke-dasharray="2 3"' if dashed else ''
        extra += f' marker-start="url(#head-{kind})"' if a.get('both') else ''
        self.out.append(f'<path d="{d}" fill="none" stroke="{color}" stroke-width="1.6"{extra} '
                        f'marker-end="url(#head-{kind})"/>')
        label = a.get('label')
        if not label:
            return
        lines = label if isinstance(label, list) else [label]
        segs = list(zip(pts, pts[1:]))
        (ax, ay), (bx, by) = max(segs, key=lambda s: abs(s[0][0] - s[1][0]) + abs(s[0][1] - s[1][1]))
        if 'label_at' in a:
            lx, ly = self.px(*a['label_at'])
            anchor = 'middle'
        elif abs(ay - by) < 0.5:                      # horizontal: centered above the line
            lx, ly, anchor = (ax + bx) / 2, ay - 7 - 13 * (len(lines) - 1), 'middle'
        else:                                         # vertical: to the right of the line
            lx, ly, anchor = ax + 7, (ay + by) / 2 - 13 * (len(lines) - 1) / 2 + 4, 'start'
        for k, line in enumerate(lines):
            self.text(lx, ly + 13 * k, line, size=11, anchor=anchor, fill=color, halo=True)

    def legend(self, y):
        x = X0 + 6
        for kind in self.used_blocks:
            fill, stroke, name = COLORS[kind]
            self.out.append(f'<rect x="{x}" y="{y - 10}" width="14" height="12" rx="2" fill="{fill}" '
                            f'stroke="{stroke}"/>')
            self.text(x + 20, y, name, size=11, anchor='start', fill='#495057')
            x += 38 + 5.7 * len(name)
        for kind in self.used_arrows:
            color, dashed, name = ARROWS[kind]
            dash = ' stroke-dasharray="2 3"' if dashed else ''
            self.out.append(f'<path d="M{x},{y - 4} L{x + 22},{y - 4}" stroke="{color}" '
                            f'stroke-width="1.6"{dash} marker-end="url(#head-{kind})"/>')
            self.text(x + 28, y, name, size=11, anchor='start', fill='#495057')
            x += 46 + 5.7 * len(name)
        if self.planned:
            self.out.append(f'<rect x="{x}" y="{y - 10}" width="14" height="12" rx="2" fill="#fff" '
                            f'stroke="#343a40" stroke-dasharray="5 3"/>')
            self.text(x + 20, y, 'planned, not built yet', size=11, anchor='start', fill='#495057')
            x += 38 + 5.7 * len('planned, not built yet')
        return x

    def svg(self):
        spec = self.spec
        cols = rows = 0
        for item in spec.get('block', []) + spec.get('group', []):
            w, h = item.get('size', [1, 1])
            cols, rows = max(cols, item['at'][0] + w), max(rows, item['at'][1] + h)
        for n in spec.get('note', []):
            rows = max(rows, n['at'][1] + 0.22 * len(n['text']) + 0.1)
        if 'size' in spec:
            cols, rows = spec['size']
        for g in spec.get('group', []):
            self.draw_group(g)
        for b in spec.get('block', []):
            self.draw_block(b)
        for a in spec.get('arrow', []):
            self.draw_arrow(a)
        for n in spec.get('note', []):
            x, y = self.px(*n['at'])
            for k, line in enumerate(n['text']):
                self.text(x + 6, y + 16 + 16 * k, line, size=12, anchor='start', fill='#343a40')
        width, height = X0 + cols * self.gw + X0, self.top + rows * self.gh + 14
        if spec.get('legend', True):
            height += 26
            width = max(width, self.legend(height - 14) + X0)
        head = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width:.0f} {height:.0f}" '
                f'width="{width:.0f}" height="{height:.0f}" font-family="{FONT}">']
        if spec.get('title'):
            head.append(f'<title>{escape(spec["title"])}</title>')
        head.append('<defs>')
        for kind, (color, _, _) in ARROWS.items():
            head.append(f'<marker id="head-{kind}" viewBox="0 0 10 10" refX="9" refY="5" '
                        f'markerWidth="7" markerHeight="7" orient="auto-start-reverse">'
                        f'<path d="M0,0 L10,5 L0,10 z" fill="{color}"/></marker>')
        head += ['</defs>', f'<rect width="{width:.0f}" height="{height:.0f}" fill="#ffffff"/>']
        if spec.get('title'):
            head.append(f'<text x="{X0 + 6}" y="{Y0 + 18}" font-size="16" font-weight="bold" '
                        f'fill="#212529">{escape(spec["title"])}</text>')
        return '\n'.join(head + self.out + ['</svg>']) + '\n'


def draw(path):
    path = pathlib.Path(path)
    with open(path, 'rb') as f:
        spec = tomllib.load(f)
    out = path.with_suffix('.svg')
    out.write_text(Diagram(spec).svg())
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('files', nargs='*', help='diagram descriptions (.toml)')
    ap.add_argument('--all', action='store_true',
                    help='every docs/img/*.toml and docs/img/*.py in the repository')
    args = ap.parse_args()
    files = [pathlib.Path(f) for f in args.files]
    scripts = []
    if args.all:
        root = pathlib.Path(__file__).resolve().parents[1]
        files += sorted(p for p in root.glob('**/docs/img/*.toml') if 'build' not in p.parts)
        scripts = sorted(p for p in root.glob('**/docs/img/*.py') if 'build' not in p.parts)
    if not files and not scripts:
        ap.error('give a .toml file or --all')
    for f in files:
        print(f'draw: {draw(f)}')
    for script in scripts:
        subprocess.run([sys.executable, str(script)], check=True)


if __name__ == '__main__':
    main()

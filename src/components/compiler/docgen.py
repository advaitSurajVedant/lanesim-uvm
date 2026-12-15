#!/usr/bin/env python3
"""docgen: draw a compiled design as Markdown figures for a design review.

    python3 src/components/compiler/docgen.py --build src/components/tile/build/acc --out <folder>
    python3 src/components/compiler/docgen.py --build src/components/tile/build/aw12/acc --out <folder>
    make docs          (in src/components/tile/: the same, for DESIGN and the newest design review)

Reads build/<design>/program.json and map.json (written by `make compile`) and writes
<out>/<top>.md with the AW that map.json gives (--aw, if given, must agree):
  - the numbers at a glance
  - the instruction mix and the work in each level
  - a data-flow graph of the whole program
  - the row map (what lives in each row of state memory)
  - the full program as a table
  - a pipeline preview: how many NOPs a pipelined tile would need for this program

Diagrams are Mermaid, which GitHub draws in place. The output depends only on the compiled
program (no dates, no hashes), so regenerating after a change shows exactly what changed in
`git diff`.
"""
import argparse
import json
import os
import sys

from lanesim import image, isa
from lanesim.netlist import CompileError


# ---- small helpers ---------------------------------------------------------------------------

def bar(n, scale=1.0):
    return '█' * max(1 if n else 0, round(n * scale))


def field(addr, nb):
    return f'{addr}{"n" if nb else ""}'


def label(text):
    """Text for a quoted Mermaid label (no double quotes, no '#' entity starts)."""
    return text.replace('"', "'").replace('#', 'no.')


def ranges(addrs):
    """[2, 3, 4, 7] -> '2-4, 7'"""
    out, start, prev = [], None, None
    for a in sorted(addrs):
        if start is None:
            start = prev = a
        elif a == prev + 1:
            prev = a
        else:
            out.append(f'{start}' if start == prev else f'{start}-{prev}')
            start = prev = a
    if start is not None:
        out.append(f'{start}' if start == prev else f'{start}-{prev}')
    return ', '.join(out)


# ---- dependence analysis, shared by the graph and the pipeline preview --------------------------

def dependences(luts):
    """For each LUT instruction (in program order), the earlier LUT instructions it reads.

    Within one simulated cycle every row field (addr, nb) is written at most once, and the
    compiler emits level by level, so a read of a field written earlier in the program is a
    read-after-write dependence. Reads of inputs, constants and flip-flop current values
    (nb = 0) have no producer inside the cycle."""
    producer, deps = {}, []
    for k, s in enumerate(luts):
        deps.append(sorted({producer[(x['addr'], x['nb'])] for x in s['srcs']
                            if (x['addr'], x['nb']) in producer}))
        producer[(s['dst']['addr'], s['dst']['nb'])] = k
    return deps


def schedule(deps, latency, reorder):
    """Issue slots for the LUTs when a result can be read `latency` slots after it issues.

    latency 1: the next instruction can read the result (the tile forwards it). Returns the slot of
    each LUT. In program order, a LUT waits (NOPs) until all its inputs are ready. Reordered,
    every slot issues the ready LUT on the longest remaining path (list scheduling)."""
    n = len(deps)
    slot = [None] * n
    if not reorder:
        t = 0
        for k in range(n):
            t = max([t] + [slot[p] + latency for p in deps[k]])
            slot[k] = t
            t += 1
        return slot
    users = [[] for _ in range(n)]
    for k, ds in enumerate(deps):
        for p in ds:
            users[p].append(k)
    height = [0] * n
    for k in reversed(range(n)):
        height[k] = 1 + max([height[u] + latency - 1 for u in users[k]], default=0)
    done, t = 0, 0
    while done < n:
        ready = [k for k in range(n) if slot[k] is None and
                 all(slot[p] is not None and slot[p] + latency <= t for p in deps[k])]
        if ready:
            k = max(ready, key=lambda k: (height[k], -k))
            slot[k] = t
            done += 1
        t += 1
    return slot


# ---- the sections -------------------------------------------------------------------------------

def at_a_glance(m, prog, out):
    n_in = sum(len(p['fields']) for p in m['inputs'])
    n_out = sum(len(p['fields']) for p in m['outputs'])
    out += ['## At a glance', '',
            '| | |', '|---|---|',
            f'| Top module | `{m["top"]}` |',
            f'| Instructions per simulated cycle | **{m["instructions"]}** '
            f'({m["luts"]} LUTs, {m["copies"]} copies, 1 EDGE) |',
            f'| Levels (longest chain of LUTs) | {m["levels"]} |',
            f'| Flip-flops | {m["flops"]} (each uses a pair of rows) |',
            f'| Rows used | {m["rows_used"]} of {isa.ROWS:,} ({100 * m["rows_used"] / isa.ROWS:.1f}%), '
            f'flip-flop pairs from row {m["ff_base"]} |',
            f'| Input bits / output bits per lane | {n_in} / {n_out} |',
            f'| Program memory used | {m["instructions"]} of {isa.ROWS:,} slots |', '']


def instruction_mix(m, steps, out):
    luts = [s for s in steps if s['op'] == 'LUT']
    out += ['## Instruction mix', '',
            'Every simulated clock cycle runs the whole program once: one instruction per tile '
            'clock.', '',
            '```mermaid', 'pie showData',
            f'    title {m["instructions"]} instructions per simulated cycle',
            f'    "LUT: logic" : {sum(not s["copy"] for s in luts)}',
            f'    "LUT: copy into a flip-flop" : {sum(s["copy"] for s in luts)}',
            '    "EDGE" : 1', '```', '',
            'A **copy** is a LUT with table `aaaa` (`y = src0`). The compiler adds one for each '
            'flip-flop whose next value is not computed by a LUT of its own: it comes straight '
            'from an input, a constant or another flip-flop.', '']
    by_level = {}
    for s in luts:
        by_level.setdefault(s['level'], [0, 0])[1 if s['copy'] else 0] += 1
    biggest = max((a + b for a, b in by_level.values()), default=1)
    scale = min(1.0, 40 / biggest)
    out += ['### Work in each level', '',
            'Level *k* holds the LUTs whose inputs are all ready after level *k* - 1. '
            'LUTs in the same level never read each other, which is what a pipelined tile '
            'needs to keep issuing without waiting.', '',
            '| Level | Logic | Copies | Total | |', '|---|---:|---:|---:|---|']
    for lvl in sorted(by_level):
        a, b = by_level[lvl]
        out.append(f'| L{lvl} | {a} | {b} | {a + b} | `{bar(a + b, scale)}` |')
    out.append('')


GRAPH_LIMIT = 80   # logic instructions; past this the graph is too big to read


def dataflow(m, steps, out):
    luts = [s for s in steps if s['op'] == 'LUT']
    out += ['## Data flow', '']
    if sum(not s['copy'] for s in luts) > GRAPH_LIMIT:
        out += [f'Not drawn: more than {GRAPH_LIMIT} logic instructions. See the program table.',
                '']
        return
    out_fields = {(a, nb ^ 1) if a >= m['ff_base'] else (a, nb): p['name']
                  for p in m['outputs'] for a, nb in p['fields']}
    producer = {(s['dst']['addr'], s['dst']['nb']): s['index'] for s in luts}
    node_of = {s['index']: (f'copies{s["level"]}' if s['copy'] else f'i{s["index"]}')
               for s in luts}
    L = ['One box per logic instruction, in bands by level from top to bottom. An arrow means '
         '"reads the result of". The small second line lists what the instruction reads from '
         'outside this cycle\'s own results: inputs, flip-flop current values and constants.', '',
         '| Shape | Meaning |', '|---|---|',
         '| rectangle | computes an internal wire (named `t<row>` if Yosys made the wire up) |',
         '| double-sided box | writes a flip-flop\'s next value (`nb = 1`) |',
         '| hexagon | computes a design output |', '',
         '```mermaid', 'flowchart TB']
    for lvl in sorted({s['level'] for s in luts}):
        members = [s for s in luts if s['level'] == lvl]
        L.append(f'    subgraph L{lvl}["Level {lvl}: {len(members)} instructions"]')
        for s in members:
            if s['copy']:
                continue
            ext = [x['name'] for x in s['srcs'] if (x['addr'], x['nb']) not in producer]
            text = label(f'{s["index"]}: {s["what"]}')
            if ext:
                text += '<br/><small>' + label(', '.join(ext)) + '</small>'
            node = node_of[s['index']]
            if s['dst']['nb']:
                L.append(f'        {node}[["{text}"]]')
            elif (s['dst']['addr'], s['dst']['nb']) in out_fields:
                L.append(f'        {node}{{{{"{text}"}}}}')
            else:
                L.append(f'        {node}["{text}"]')
        copies = [s for s in members if s['copy']]
        if copies:
            shown = [f'{s["what"].replace("next ", "").replace(" (copy)", "")} '
                     f'from {s["srcs"][0]["name"]}' for s in copies[:12]]
            if len(copies) > 12:
                shown.append(f'and {len(copies) - 12} more')
            L.append(f'        copies{lvl}[["{len(copies)} copies into flip-flops<br/><small>'
                     f'{label(", ".join(shown))}</small>"]]')
        L.append('    end')
    edges = []
    for s in luts:
        for x in s['srcs']:
            key = (x['addr'], x['nb'])
            if key in producer:
                e = f'    {node_of[producer[key]]} --> {node_of[s["index"]]}'
                if e not in edges:
                    edges.append(e)
    L += edges + ['```', '']
    out += L


def row_map(m, out):
    rows = m['_rows']
    n_flop = sum(r['role'] == 'flop' for r in rows)
    groups = [('const', 'constants', 'row 0 is all 0s, row 1 all 1s; unused LUT inputs read row 0'),
              ('input', 'inputs', 'written by the host before every simulated cycle'),
              ('lut', 'LUT results', 'internal wires and combinational outputs, rewritten '
                                     'every cycle'),
              ('flop', 'flip-flop pairs', 'row 2k+0 and 2k+1 hold the current and next value; '
                                          '`bank` decides which is which')]
    out += ['## Row map', '',
            f'{m["rows_used"]} of the {isa.ROWS:,} rows are used. Each row is 64 bits: bit *i* belongs '
            'to lane (test) *i*.', '',
            '| Rows | Holds | Signals | Notes |', '|---|---|---|---|']
    for role, title, note in groups:
        rs = [r for r in rows if r['role'] == role]
        if not rs:
            continue
        if role == 'flop':
            span = f'{rs[0]["addr"]}-{rs[-1]["addr"] + 1}'
            names = ', '.join(r['name'] for r in rs)
            title = f'{title} ({n_flop})'
        else:
            span = ranges(r['addr'] for r in rs)
            names = ', '.join(r['name'] for r in rs)
        out.append(f'| {span} | {title} | {names} | {note} |')
    out += ['', '<details><summary>Every row</summary>', '',
            '| Row | Holds | Signal | Start value |', '|---:|---|---|---|']
    for r in rows:
        if r['role'] == 'flop':
            out.append(f'| {r["addr"]}, {r["addr"] + 1} | flip-flop pair | `{r["name"]}` | '
                       f'{r.get("init", 0)} |')
        else:
            out.append(f'| {r["addr"]} | {r["role"]} | `{r["name"]}` | |')
    out += ['', '</details>', '']


def listing(m, steps, out):
    out += ['## The program', '',
            'Reads and writes are row fields: `28` is row 28 with `nb = 0` (current value), '
            '`28n` is `nb = 1` (the next value of a flip-flop). The table is the LUT\'s truth '
            'table in hex: bit *k* is the output when the inputs, read as a number with the '
            'first source as bit 0, equal *k*.', '',
            '| # | Level | Op | Table | Reads | Writes | Computes |',
            '|---:|---|---|---|---|---|---|']
    for s in steps:
        if s['op'] == 'EDGE':
            out.append(f'| {s["index"]} | | EDGE | | | | end of the simulated cycle: flip `bank` |')
            continue
        if s['op'] == 'NOP':
            out.append(f'| {s["index"]} | | NOP | | | | wait for a result still in the pipeline |')
            continue
        reads = ', '.join(f'{field(x["addr"], x["nb"])} `{x["name"]}`' for x in s['srcs'])
        op = 'LUT (copy)' if s['copy'] else 'LUT'
        out.append(f'| {s["index"]} | L{s["level"]} | {op} | `{s["tt"]:04x}` | {reads} | '
                   f'{field(s["dst"]["addr"], s["dst"]["nb"])} | {s["what"]} |')
    out.append('')


def pipeline_preview(m, steps, out):
    luts = [s for s in steps if s['op'] == 'LUT']
    deps = dependences(luts)
    dist = {}
    for k, ds in enumerate(deps):
        for p in ds:
            dist[k - p] = dist.get(k - p, 0) + 1
    n_pairs = sum(dist.values())
    out += ['## Pipeline preview', '',
            'The tile forwards results, so a result can be read by the very next instruction. '
            'Without forwarding it could only be read *latency* slots after it issues. '
            'These numbers come from this program\'s read-after-write pairs.', '',
            f'### Distance from each write to its reads ({n_pairs} pairs)', '',
            '| Distance (slots) | Pairs | |', '|---:|---:|---|']
    short = sorted(d for d in dist if d <= 8)
    for d in short:
        out.append(f'| {d} | {dist[d]} | `{bar(dist[d])}` |')
    longer = sum(c for d, c in dist.items() if d > 8)
    if longer:
        out.append(f'| more than 8 | {longer} | `{bar(longer)}` |')
    out += ['', '### Slots per simulated cycle at each latency', '',
            'Program order keeps the compiler\'s order and pads with NOPs. Reordered moves a ready '
            'instruction into the gap when one exists (list scheduling, longest path first). '
            'EDGE is not counted.', '',
            '| Latency | Program order: slots (NOPs) | Reordered: slots (NOPs) |',
            '|---:|---:|---:|']
    for lat in range(1, 7):
        rows = []
        for reorder in (False, True):
            slot = schedule(deps, lat, reorder)
            total = (max(slot) + 1) if slot else 0
            rows.append(f'{total} ({total - len(luts)})')
        note = ' (the tile: results are forwarded)' if lat == 1 else ''
        out.append(f'| {lat}{note} | {rows[0]} | {rows[1]} |')
    out.append('')


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('--build', required=True, help='build folder of a compiled design')
    ap.add_argument('--out', required=True, help='folder to write <top>.md into')
    ap.add_argument('--aw', type=int, default=None,
                    help=f'row address bits the design was compiled for, {image.AW_MIN} to '
                         f'{image.AW_MAX}: the rows and the program memory of a tile are 2^AW. '
                         f'Default: aw in map.json, or {isa.DEFAULT_AW} for a map.json without it')
    args = ap.parse_args()
    try:
        if args.aw is not None:
            image.check_aw_flag(args.aw)
    except CompileError as e:
        print(f'docgen: error: {e}', file=sys.stderr)
        return 1
    try:
        with open(os.path.join(args.build, 'map.json')) as f:
            m = json.load(f)
        with open(os.path.join(args.build, 'program.json')) as f:
            prog = json.load(f)
    except FileNotFoundError as e:
        print(f'docgen: {e.filename} not found; run `make compile` first', file=sys.stderr)
        return 1
    if 'aw' in m and args.aw is not None and args.aw != m['aw']:
        print(f'docgen: error: --aw {args.aw}, but {args.build} was compiled for AW {m["aw"]} '
              '(map.json)', file=sys.stderr)
        return 1
    isa.set_aw(m.get('aw', isa.DEFAULT_AW if args.aw is None else args.aw))
    m['_rows'] = prog['rows']
    steps = prog['steps']

    out = [f'# {m["top"]}: the compiled program, drawn', '',
           f'> Generated by `make docs` (`src/components/compiler/docgen.py`) from `{args.build}`. '
           'Do not edit by hand: change the design or the compiler and regenerate.', '']
    at_a_glance(m, prog, out)
    instruction_mix(m, steps, out)
    dataflow(m, steps, out)
    row_map(m, out)
    pipeline_preview(m, steps, out)
    listing(m, steps, out)

    os.makedirs(args.out, exist_ok=True)
    path = os.path.join(args.out, f'{m["top"]}.md')
    with open(path, 'w') as f:
        f.write('\n'.join(out).rstrip() + '\n')
    print(f'docgen: wrote {path}')
    return 0


if __name__ == '__main__':
    sys.exit(main())

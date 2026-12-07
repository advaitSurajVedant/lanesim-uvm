#!/usr/bin/env python3
"""coverage.py: line and toggle coverage of a component's RTL, from Verilator coverage data files.

    tools/coverage.py --flist <file list> [--flist ...] [--rtl <file> ...] --out <folder>
                      [--vendored <glob> ...] [--component <glob> ...] [--exclude <file>] [--strict]
                      <data file> ...
    tools/coverage.py --flist rtl/tile.f --out build/cov build/cov/isa/data/*.dat

Reads the data files a simulator built with `verilator --coverage-line --coverage-toggle` writes
(one per test, `+verilator+coverage+file+<file>`) and the RTL files, from each --flist (a .f file,
paths relative to its folder) and each --rtl. Writes into --out:

    merged.dat      every data file merged (`verilator_coverage --write`)
    rtl.dat         merged.dat with only the points of the RTL files
    summary.txt     the table this prints: per RTL file, line and toggle points hit / total and %
    holes.txt       every point never hit and not excluded: file, line, kind, block or signal[bit]
    annotated/      the RTL sources with the count of every point (`verilator_coverage --annotate`)

Points, as Verilator 5.055 writes them. Its installed help only lists the options; the data file
keys are named in include/verilated_cov_key.h (`linescov`: the lines a point covers), and the rest
was read from the data files of a small test design. A line point is one block of statements (an
always body, or one arm of an if or a case) with the source lines it spans, not every line. A
toggle point is one bit of a signal in one direction: each bit has two, `0->1` and `1->0`. A point
is hit if its count is 1 or more. Points of every instance and every parameter set of a module
are added into one (same file, line, column, kind and name).

Only the RTL files given are counted: testbench, UVM, interface and other files in the data are
dropped. Files matching --vendored (a glob on the path as printed) get their own rows, marked
"vendored, not ours, no target", stay out of the total, and their holes are not listed. Files
matching --component get the same treatment in a block of their own, marked "closed in its
component, no target": a level that compiles another component's RTL counts only its own files.

--exclude names a file of exclusions, one per line, three fields separated by white space:

    <file glob>   <line, first-last, or signal glob>   <reason, the rest of the line>
    rtl/tile_ctrl.sv   120-124    planted bug, BUGS bit 1, constant 0 in a normal build
    rtl/tile.sv        cycles[3*  upper bits of the cycle counter

A line or range matches the points whose line is in it (a toggle point's line is the signal's
declaration); `79:if` matches only the line points of that kind (`if`, `else`, `block`, ...), since
an if with no else has an `if` and an `else` point on the same line. A signal glob matches toggle points by signal[bit], with or without the direction;
brackets are literal, `*` and `?` are wildcards. `#` starts a comment. A point takes the first
entry that matches it. Excluded points are counted apart from hit ones, and summary.txt ends with
one line per entry: the entry, its reason, the points it excludes and the points it matches that
were hit. --strict: exit 1 if any point of our RTL is neither hit nor excluded, if an entry
excludes no point (stale), or if an entry matches a point that was hit (the reason is wrong or the
glob too wide). Otherwise the exit code is 0 unless an input is missing or verilator_coverage fails.
"""
import argparse
import fnmatch
import os
import re
import shutil
import subprocess
import sys
from collections import defaultdict

KINDS = ('line', 'toggle')
VENDORED = 'vendored, not ours, no target'
COMPONENT = 'closed in its component, no target'


def read_flist(path):
    base = os.path.dirname(path)
    with open(path) as f:
        return [os.path.join(base, ln.strip()) for ln in f if ln.strip() and not ln.startswith('#')]


def norm(path):
    return os.path.realpath(path)


def show(path):
    """The path as printed: relative to the current folder, normalized."""
    return os.path.normpath(os.path.relpath(path))


def read_points(dat):
    """Yield (keys dict, count, raw line) for every point of a Verilator coverage data file."""
    with open(dat, errors='replace') as f:
        for raw in f:
            if not raw.startswith("C '"):
                continue
            body, _, count = raw.rstrip('\n').rpartition("' ")
            keys = {}
            for field in body[3:].split('\x01'):
                k, sep, v = field.partition('\x02')
                if sep:
                    keys[k] = v
            yield keys, int(count), raw


def read_exclusions(path):
    entries = []
    with open(path) as f:
        for n, ln in enumerate(f, 1):
            ln = ln.split('#', 1)[0].strip()
            if not ln:
                continue
            parts = ln.split(None, 2)
            if len(parts) < 3:
                sys.exit(f'{path}:{n}: needs a file, a line or signal, and a reason')
            entries.append(dict(file=parts[0], what=parts[1], reason=parts[2], where=f'{path}:{n}', used=0, hit=0))
    return entries


def excluded_by(entries, fname, p):
    """The first entry that matches point p, or None. Counts the point in it: used if p was never
    hit, hit if it was."""
    for e in entries:
        if not (fnmatch.fnmatch(fname, e['file']) or
                ('/' not in e['file'] and fnmatch.fnmatch(os.path.basename(fname), e['file']))):
            continue
        m = re.fullmatch(r'(\d+)(?:-(\d+))?(?::(\w+))?', e['what'])
        if m:
            lo, hi = int(m.group(1)), int(m.group(2) or m.group(1))
            hit = lo <= p['line'] <= hi and (not m.group(3) or (p['kind'] == 'line' and p['name'] == m.group(3)))
        else:
            pat = e['what'].replace('[', '\x00').replace(']', '[]]').replace('\x00', '[[]')  # [ ] literal
            hit = p['kind'] == 'toggle' and (fnmatch.fnmatchcase(p['name'], pat) or
                                             fnmatch.fnmatchcase(p['name'].split(':')[0], pat))
        if hit:
            e['used' if p['count'] == 0 else 'hit'] += 1
            return e
    return None


def pct(hit, total):
    return f'{100.0 * hit / total:5.1f}%' if total else '    -'


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('data', nargs='+', help='coverage data files, one per test')
    ap.add_argument('--flist', action='append', default=[], help='.f file list of the RTL')
    ap.add_argument('--rtl', action='append', default=[], help='one more RTL file')
    ap.add_argument('--out', required=True, help='output folder')
    ap.add_argument('--vendored', action='append', default=[], help='glob of third-party RTL files')
    ap.add_argument('--component', action='append', default=[],
                    help="glob of another component's RTL files, closed in that component")
    ap.add_argument('--exclude', help='exclusion file')
    ap.add_argument('--strict', action='store_true', help='exit 1 on a point neither hit nor excluded')
    ap.add_argument('--title', default='', help='first line of the table')
    ap.add_argument('--vcov', default='verilator_coverage', help='verilator_coverage to run')
    args = ap.parse_args()

    rtl = []
    for fl in args.flist:
        rtl += read_flist(fl)
    rtl += args.rtl
    if not rtl:
        sys.exit('no RTL files: give --flist or --rtl')
    order = {}
    for p in rtl:
        if not os.path.exists(p):
            sys.exit(f'RTL file not found: {p}')
        order.setdefault(norm(p), len(order))
    missing = [d for d in args.data if not os.path.exists(d)]
    if missing:
        sys.exit(f'data file not found: {" ".join(missing)}')
    os.makedirs(args.out, exist_ok=True)

    merged = os.path.join(args.out, 'merged.dat')
    r = subprocess.run([args.vcov, '--write', merged] + args.data, capture_output=True, text=True)
    if r.returncode or not os.path.exists(merged):
        sys.exit(f'{args.vcov} --write failed:\n{r.stdout}{r.stderr}')

    # One point per (file, line, column, kind, name): instances and parameter sets added up.
    points = {}
    keep = []
    for keys, count, raw in read_points(merged):
        kind = keys.get('t')
        real = norm(keys.get('f', ''))
        if kind not in KINDS or real not in order:
            continue
        keep.append(raw)
        key = (real, int(keys.get('l', 0)), int(keys.get('n', 0)), kind, keys.get('o', ''))
        p = points.setdefault(key, dict(line=key[1], kind=kind, name=key[4], lines=keys.get('S', ''),
                                        count=0))
        p['count'] += count
    rtl_dat = os.path.join(args.out, 'rtl.dat')
    with open(rtl_dat, 'w') as f:
        f.write('# SystemC::Coverage-3\n')
        f.writelines(keep)

    excl = read_exclusions(args.exclude) if args.exclude else []
    vendored = lambda name: any(fnmatch.fnmatch(name, g) for g in args.vendored)  # noqa: E731
    component = lambda name: any(fnmatch.fnmatch(name, g) for g in args.component)  # noqa: E731
    apart = lambda name: vendored(name) or component(name)  # noqa: E731
    stats = defaultdict(lambda: {k: [0, 0, 0] for k in KINDS})      # file: kind: [hit, excl, total]
    holes = defaultdict(list)
    for (real, _, _, kind, _), p in sorted(points.items(), key=lambda kv: (order[kv[0][0]], kv[0][1:])):
        fname = show(real)
        s = stats[real][kind]
        s[2] += 1
        e = excluded_by(excl, fname, p)
        if p['count'] > 0:
            s[0] += 1
        elif e:
            s[1] += 1
        elif not apart(fname):
            holes[real].append(p)

    names = sorted(order, key=order.get)
    width = max(len(show(n)) for n in names) + 2
    has_excl = bool(excl)
    head = f'{"file":<{width}}{"line hit/total":>16} {"%":>6} {"toggle hit/total":>18} {"%":>6}'
    if has_excl:
        head += f' {"excluded line/toggle":>21}'
    lines = ([args.title] if args.title else []) + [head]

    def row(label, st, note=''):
        ln, tg = st['line'], st['toggle']
        text = (f'{label:<{width}}{f"{ln[0]}/{ln[2]}":>16} {pct(ln[0], ln[2]):>6} '
                f'{f"{tg[0]}/{tg[2]}":>18} {pct(tg[0], tg[2]):>6}')
        if has_excl:
            text += f' {f"{ln[1]}/{tg[1]}":>21}'
        return text + (f'  {note}' if note else '')

    total = {k: [0, 0, 0] for k in KINDS}
    vend_rows, comp_rows = [], []
    for real in names:
        st = stats[real]
        if vendored(show(real)):
            vend_rows.append(row(show(real), st, VENDORED))
            continue
        if component(show(real)):
            comp_rows.append(row(show(real), st, COMPONENT))
            continue
        lines.append(row(show(real), st))
        for k in KINDS:
            total[k] = [a + b for a, b in zip(total[k], st[k])]
    lines.append(row('total', total))
    lines += vend_rows
    if comp_rows:
        lines.append(f'{COMPONENT}:')
        lines += comp_rows
    n_holes = sum(len(v) for v in holes.values())
    lines.append(f'{len(args.data)} data files; {n_holes} points of our RTL never hit'
                 + (' and not excluded' if has_excl else '') + f', listed in {show(args.out)}/holes.txt')
    bad = 0
    if excl:
        lines.append('exclusions: entry, reason, points excluded, points matched that were hit')
    for e in excl:
        note = ''
        if not e['used']:
            note = '  STALE: excludes nothing'
        if e['hit']:
            note += '  WRONG: matches a hit point'
        bad += bool(note)
        lines.append(f'  {e["file"]} {e["what"]}: {e["reason"]}: {e["used"]} excluded, {e["hit"]} hit{note}')
    table = '\n'.join(lines)
    print(table)
    with open(os.path.join(args.out, 'summary.txt'), 'w') as f:
        f.write(table + '\n')

    with open(os.path.join(args.out, 'holes.txt'), 'w') as f:
        f.write(f'# points never hit: file:line, kind, then the block (lines it spans) or signal[bit] '
                f'and direction. {n_holes} points.\n')
        for real in names:
            for p in holes.get(real, []):
                what = f'{p["name"]} (lines {p["lines"]})' if p['kind'] == 'line' else p['name']
                f.write(f'{show(real)}:{p["line"]}\t{p["kind"]}\t{what}\n')

    ann = os.path.join(args.out, 'annotated')
    shutil.rmtree(ann, ignore_errors=True)
    r = subprocess.run([args.vcov, '--annotate', ann, '--annotate-min', '1', '--annotate-points', rtl_dat],
                       capture_output=True, text=True)
    if r.returncode:
        sys.exit(f'{args.vcov} --annotate failed:\n{r.stdout}{r.stderr}')

    if args.strict and (n_holes or bad):
        print(f'--strict: {n_holes} points neither hit nor excluded, {bad} exclusions stale or wrong')
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())

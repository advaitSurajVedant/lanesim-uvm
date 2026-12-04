#!/usr/bin/env python3
"""check_repo.py: check that the repository follows its own layout rules. Reads files only.

    tools/check_repo.py            prints every problem; exit code 1 if there is one

A part is a top-level folder with a README.md (tools/ and docs/ are not parts). The rules:

    parts      every part has README.md and a test plan (uvm/README.md or tests/README.md);
               the top-level README links to every part
    rtl        a part with rtl/ has rtl/<part>.f; every file it lists exists; every file in
               rtl/ is listed; every RTL file name starts with the part's name
    figures    every docs/img/<name>.svg has its source beside it (<name>.toml or <name>.py),
               and every source has its .svg
    markdown   every relative link and image resolves; no Mermaid blocks
               (design reviews, */docs/reviews/NNN-*, are frozen: only their images are checked)
    stale      none of the old names in STALE appear outside the frozen reviews
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
NOT_PARTS = {'tools', 'docs'}
# old names that must not come back: (text, what replaced it)
STALE = [
    ('TESTPLAN.md', 'uvm/README.md or tests/README.md'),
    ('scripts/', 'tools/ (shared) or the part folder'),
    ('lanesim_pkg', 'tile_pkg'),
    ('lanesim_tile', 'tile'),
    ('fuzz_banks', 'compiler/tests/test_banks.py'),
]
LINK = re.compile(r'!?\[[^\]]*\]\(([^)\s]+)\)')


def frozen(path):
    return bool(re.search(r'/docs/reviews/\d{3}-', path.as_posix()))


def tracked(pattern):
    skip = {'build', 'node_modules', '__pycache__', '.git'}
    return sorted(p for p in ROOT.glob(pattern) if not skip & set(p.relative_to(ROOT).parts))


def main():
    bad = []

    def problem(path, text):
        bad.append(f'{pathlib.Path(path).relative_to(ROOT)}: {text}')

    parts = sorted(d for d in ROOT.iterdir()
                   if d.is_dir() and not d.name.startswith('.') and d.name not in NOT_PARTS
                   and (d / 'README.md').exists())
    top = (ROOT / 'README.md').read_text() if (ROOT / 'README.md').exists() else ''
    if not top:
        bad.append('README.md: missing')

    for part in parts:
        if not any((part / t).exists() for t in ('uvm/README.md', 'tests/README.md')) \
                and any((part / d).exists() for d in ('rtl', 'uvm', 'tests')):
            problem(part, 'no test plan (uvm/README.md or tests/README.md)')
        if f']({part.name}/README.md)' not in top:
            problem(part, 'not linked from the top-level README')
        rtl = part / 'rtl'
        if rtl.is_dir():
            flist = rtl / f'{part.name}.f'
            if not flist.exists():
                problem(rtl, f'no file list {part.name}.f')
            else:
                listed = flist.read_text().split()
                for name in listed:
                    if not (rtl / name).exists():
                        problem(flist, f'lists {name}, which does not exist')
                for f in sorted(rtl.glob('*.sv')) + sorted(rtl.glob('*.v')):
                    if f.name not in listed:
                        problem(f, f'not in {flist.name}')
                    if not f.name.startswith(part.name):
                        problem(f, f'name does not start with "{part.name}"')

    for svg in tracked('**/docs/img/*.svg'):
        if not (svg.with_suffix('.toml').exists() or svg.with_suffix('.py').exists()):
            problem(svg, 'no source beside it (.toml or .py)')
    for src in tracked('**/docs/img/*.toml') + tracked('**/docs/img/*.py'):
        if not src.with_suffix('.svg').exists():
            problem(src, 'not drawn: run tools/draw.py --all')

    for md in tracked('**/*.md'):
        if md.name == 'TEMPLATE.md' or 'templates' in md.parts:
            continue                                  # a template's links are filled in later
        text = md.read_text()
        prose = re.sub(r'```.*?```|`[^`\n]*`', '', text, flags=re.S)   # examples in code are not links
        for target in LINK.findall(prose):
            if re.match(r'[a-z]+:', target) or target.startswith('#'):
                continue
            is_image = target.lower().endswith(('.svg', '.png', '.jpg'))
            if frozen(md) and not is_image:
                continue
            if not (md.parent / target.split('#')[0]).exists():
                problem(md, f'link to {target} does not resolve')
        if frozen(md) or '/skills/' in md.as_posix():
            continue
        if '```mermaid' in text:
            problem(md, 'Mermaid block: draw it with tools/draw.py instead')
    for f in tracked('**/*'):
        if not f.is_file() or frozen(f) or f.suffix in ('.svg', '.png', '.hex', '.pyc') \
                or f.name == 'check_repo.py' or '/skills/' in f.as_posix():
            continue
        try:
            text = f.read_text()
        except UnicodeDecodeError:
            continue
        for old, new in STALE:
            if old in text:
                problem(f, f'old name "{old}" (now: {new})')

    for line in bad:
        print(line)
    print(f'check_repo: {len(parts)} parts ({", ".join(p.name for p in parts)}), '
          f'{len(bad)} problem{"" if len(bad) == 1 else "s"}')
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())

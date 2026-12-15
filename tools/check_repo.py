#!/usr/bin/env python3
"""check_repo.py: check that the repository follows its own layout rules. Reads files only.

    tools/check_repo.py            prints every problem; exit code 1 if there is one

A component is a folder of src/components/ with a README.md. The top level is src/rtl/ and
src/uvm/ (and src/fw/, if it exists). The rules:

    components every component has README.md and a test plan (uvm/README.md or tests/README.md);
               the top-level README links to every component
    rtl        a component with rtl/ has rtl/<component>.f; every file it lists exists; every file in
               rtl/ is listed; every RTL file name starts with the component's name
    top level  src/README.md exists; the same file-list rules for src/rtl/, with the names system
               and lanesim (src/rtl/system.f, src/rtl/lanesim.f: every file in src/rtl/ is in one of
               them and starts with one of the names); src/uvm/README.md exists; the top-level
               README links src/rtl/README.md and src/uvm/README.md; src/fw/, if it exists, has a
               README.md that the top-level README links; each src/rtl/*.f holds every file of each
               component list it uses (rtl/<component>.f, paths resolved), in that list's order,
               but for the files TOP_OMITS names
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
SRC = ROOT / 'src'
COMPONENTS = SRC / 'components'
TOP = ('system', 'lanesim')   # names of the top-level RTL: src/rtl/<name>.f, src/rtl/<name>*.sv
# old names that must not come back: (text, what replaced it)
STALE = [
    ('TESTPLAN.md', 'uvm/README.md or tests/README.md'),
    ('scripts/', 'tools/ (shared) or the component folder'),
    ('lanesim_pkg', 'tile_pkg'),
    ('lanesim_tile', 'tile'),
    ('fuzz_banks', 'src/components/compiler/tests/test_banks.py'),
]
# Component files a top-level list leaves out on purpose: (top-level list, file of the component's
# list). system has no register front-end, so system.f omits hostlink_regs.sv. (lanesim.f lists it
# after system.sv, which is still after hostlink.sv: in order, so no exception is needed for it.)
TOP_OMITS = {
    ('system.f', 'hostlink/rtl/hostlink_regs.sv'),
}
LINK = re.compile(r'!?\[[^\]]*\]\(([^)\s]+)\)')


def components():
    """The components: the folders of src/components/ that have a README.md."""
    if not COMPONENTS.is_dir():
        return []
    return sorted(d for d in COMPONENTS.iterdir() if d.is_dir() and not d.name.startswith('.')
                  and (d / 'README.md').exists())


def frozen(path):
    return bool(re.search(r'/docs/reviews/\d{3}-', path.as_posix()))


def tracked(pattern):
    skip = {'build', 'node_modules', '__pycache__', '.git'}
    return sorted(p for p in ROOT.glob(pattern) if not skip & set(p.relative_to(ROOT).parts))


def main():
    bad = []

    def problem(path, text):
        bad.append(f'{pathlib.Path(path).relative_to(ROOT)}: {text}')

    def check_rtl(rtl, names):         # the rtl/<name>.f lists hold exactly the files of rtl/
        names = (names,) if isinstance(names, str) else names
        listed = set()
        for name in names:
            flist = rtl / f'{name}.f'
            if not flist.exists():
                problem(rtl, f'no file list {name}.f')
                continue
            for entry in flist.read_text().split():
                listed.add(pathlib.Path(entry).name if '/' not in entry else entry)
                if not (rtl / entry).exists():
                    problem(flist, f'lists {entry}, which does not exist')
        lists = ' or '.join(f'{n}.f' for n in names)
        for f in sorted(rtl.glob('*.sv')) + sorted(rtl.glob('*.v')):
            if f.name not in listed:
                problem(f, f'not in {lists}')
            if not f.name.startswith(names):
                problem(f, 'name does not start with ' + ' or '.join(f'"{n}"' for n in names))

    def check_top_order(comps):        # each src/rtl/*.f holds each component list it uses, in order
        def resolved(flist):
            return [(flist.parent / e).resolve() for e in flist.read_text().split()]
        lists = [(c, c / 'rtl' / f'{c.name}.f') for c in comps if (c / 'rtl' / f'{c.name}.f').exists()]
        for flist in sorted((SRC / 'rtl').glob('*.f')):
            have = resolved(flist)
            omit = {COMPONENTS / f for t, f in TOP_OMITS if t == flist.name}
            for f in sorted(omit & set(have)):
                problem(flist, f'lists {f.relative_to(ROOT)}, which TOP_OMITS says it leaves out')
            for c, clist in lists:
                want = resolved(clist)
                if not set(want) & set(have):
                    continue                  # this top-level list does not use the component
                pos = 0
                for f in want:
                    if f in omit:
                        continue
                    if f not in have[pos:]:
                        where = 'is missing' if f not in have else 'is out of order'
                        problem(flist, f'{f.relative_to(ROOT)} of {clist.relative_to(ROOT)} {where}')
                        break
                    pos = have.index(f, pos) + 1

    comps = components()
    top = (ROOT / 'README.md').read_text() if (ROOT / 'README.md').exists() else ''
    if not top:
        bad.append('README.md: missing')

    for component in comps:
        if not any((component / t).exists() for t in ('uvm/README.md', 'tests/README.md')) \
                and any((component / d).exists() for d in ('rtl', 'uvm', 'tests')):
            problem(component, 'no test plan (uvm/README.md or tests/README.md)')
        if f']({component.relative_to(ROOT).as_posix()}/README.md)' not in top:
            problem(component, 'not linked from the top-level README')
        if (component / 'rtl').is_dir():
            check_rtl(component / 'rtl', component.name)

    if not (SRC / 'README.md').exists():
        problem(SRC, 'no README.md')
    check_rtl(SRC / 'rtl', TOP)
    check_top_order(comps)
    if not (SRC / 'uvm/README.md').exists():
        problem(SRC / 'uvm', 'no test plan src/uvm/README.md')
    for page in ('src/rtl/README.md', 'src/uvm/README.md'):
        if f']({page})' not in top:
            bad.append(f'README.md: does not link {page}')
    if (SRC / 'fw').is_dir():
        if not (SRC / 'fw/README.md').exists():
            problem(SRC / 'fw', 'no README.md')
        if '](src/fw/README.md)' not in top:
            bad.append('README.md: does not link src/fw/README.md')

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
    print(f'check_repo: {len(comps)} components ({", ".join(p.name for p in comps)}) and the top level '
          f'(src/rtl/, src/fw/, src/uvm/), {len(bad)} problem{"" if len(bad) == 1 else "s"}')
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())

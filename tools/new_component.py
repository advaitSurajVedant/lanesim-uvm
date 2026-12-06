#!/usr/bin/env python3
"""new_component.py: create the folder of a new component from the templates in tools/templates/.

    tools/new_component.py <name>               a hardware component: README.md, rtl/, uvm/, docs/img/
    tools/new_component.py <name> --software    a software component: README.md, tests/, docs/img/

Writes only files that do not exist yet. Afterwards: fill in <name>/README.md, add the component to
the Components table of the top-level README, and run tools/check_repo.py.

Not for the top level: src/rtl/, src/fw/ (the firmware of lanesim) and src/uvm/ are not components.
"""
import argparse
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
TEMPLATES = ROOT / 'tools' / 'templates'


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('name', help='folder name of the component: lower case, digits, underscores')
    ap.add_argument('--software', action='store_true', help='tests/ with pytest instead of uvm/')
    args = ap.parse_args()
    if not re.fullmatch(r'[a-z][a-z0-9_]*', args.name):
        ap.error('the name must be lower case letters, digits and underscores')
    component = ROOT / 'src' / 'components' / args.name
    plan = 'tests/README.md' if args.software else 'uvm/README.md'
    files = {
        'README.md': 'README.spec.md',
        plan: 'README.tests.md' if args.software else 'README.testplan.md',
        'docs/img/interface.toml': 'interface.toml',
    }
    for target, template in files.items():
        out = component / target
        if out.exists():
            print(f'new_component: kept {out.relative_to(ROOT)}')
            continue
        out.parent.mkdir(parents=True, exist_ok=True)
        text = (TEMPLATES / template).read_text()
        out.write_text(text.replace('[TESTPLAN](TESTPLAN)', f'[{plan}]({plan})')
                           .replace('COMPONENT', args.name))
        print(f'new_component: wrote {out.relative_to(ROOT)}')
    if not args.software:
        flist = component / 'rtl' / f'{args.name}.f'
        if not flist.exists():
            flist.parent.mkdir(parents=True, exist_ok=True)
            flist.write_text('')
            print(f'new_component: wrote {flist.relative_to(ROOT)} (empty: list RTL files in compile order)')
    subprocess.run([sys.executable, str(ROOT / 'tools' / 'draw.py'),
                    str(component / 'docs' / 'img' / 'interface.toml')], check=True)
    print(f'new_component: next, add {args.name} to the Components table in README.md, '
          'then run tools/check_repo.py')


if __name__ == '__main__':
    main()

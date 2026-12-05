#!/usr/bin/env python3
"""new_part.py: create the folder of a new part from the templates in tools/templates/.

    tools/new_part.py <name>               a hardware part: README.md, rtl/, uvm/, docs/img/
    tools/new_part.py <name> --software    a software part: README.md, tests/, docs/img/

Writes only files that do not exist yet. Afterwards: fill in <name>/README.md, add the part to
the Parts table of the top-level README, and run tools/check_repo.py.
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
    ap.add_argument('name', help='folder name of the part: lower case, digits, underscores')
    ap.add_argument('--software', action='store_true', help='tests/ with pytest instead of uvm/')
    args = ap.parse_args()
    if not re.fullmatch(r'[a-z][a-z0-9_]*', args.name):
        ap.error('the name must be lower case letters, digits and underscores')
    if args.name in ('rtl', 'uvm', 'tools', 'docs'):
        ap.error(f'{args.name}/ in the main directory is not a part (see tools/check_repo.py)')
    part = ROOT / args.name
    plan = 'tests/README.md' if args.software else 'uvm/README.md'
    files = {
        'README.md': 'README.spec.md',
        plan: 'README.tests.md' if args.software else 'README.testplan.md',
        'docs/img/interface.toml': 'interface.toml',
    }
    for target, template in files.items():
        out = part / target
        if out.exists():
            print(f'new_part: kept {out.relative_to(ROOT)}')
            continue
        out.parent.mkdir(parents=True, exist_ok=True)
        text = (TEMPLATES / template).read_text()
        out.write_text(text.replace('[TESTPLAN](TESTPLAN)', f'[{plan}]({plan})')
                           .replace('PART', args.name))
        print(f'new_part: wrote {out.relative_to(ROOT)}')
    if not args.software:
        flist = part / 'rtl' / f'{args.name}.f'
        if not flist.exists():
            flist.parent.mkdir(parents=True, exist_ok=True)
            flist.write_text('')
            print(f'new_part: wrote {flist.relative_to(ROOT)} (empty: list RTL files in compile order)')
    subprocess.run([sys.executable, str(ROOT / 'tools' / 'draw.py'),
                    str(part / 'docs' / 'img' / 'interface.toml')], check=True)
    print(f'new_part: next, add {args.name} to the Parts table in README.md, '
          'then run tools/check_repo.py')


if __name__ == '__main__':
    main()

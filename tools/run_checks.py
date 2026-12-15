#!/usr/bin/env python3
"""run_checks.py: run every check of the repository and print one table.

    tools/run_checks.py [--level quick|default|full] [--seed N] [--jobs N] [--only TEXT]
                        [--list] [--keep-going] [--min-free-gb G] [--aw N]
    make check-quick | make check | make check-full        (the same, through the top Makefile)

Levels, each a superset of the one before:

    quick    tools/check_repo.py; `make lint` in every component and in the main directory;
             the pytest of every software component (a component with tests/ and no Makefile);
             `make fw` in the main directory (the firmware of lanesim, src/fw/); `make size-checks`
             in the main directory (each build-time size check stops a build with a bad value)
    default  quick, plus `make regress` and every `make <x>-regress` of each component, and
             `make regress` in the main directory
    full     default, plus `make mutants` in every folder, with one extra step just before
             main-mutants: main-ls-long (`make ls-long` in the main directory, mac4's machine
             tests at full length, which must pass); then `make coverage` (line and toggle
             coverage of the RTL, tools/coverage.py --strict: a point neither hit nor excluded
             fails it, as does a failed build or test), then `make perf`, `synth`, `depth`, `fmax`

Components are found as tools/check_repo.py finds them. A component's steps are the targets its Makefile
has; a target it lacks is shown as `skipped`. A step passes on exit code 0 and nothing else is
read from its log: the Makefile targets fail on a failed test (tools/regress.py exits 1).
Each step runs in its folder with JOBS (and SEED, if given) and writes build/checks/<step>.log.
The table is also written to build/checks/summary.txt. Exit code 0 only if nothing failed.

--aw N (10 to 12): every make step gets AW=N (tiles with N row address bits) and the logs and the
summary go to build/awN/checks/. A step whose folder's Makefile does not take AW (no
`TAKES_AW := yes` line: the cpu), the pytest of a software component, check_repo and main-fw
(the firmware does not depend on AW) are shown as `skipped`: they would repeat the default run. So is `depth`, which
takes AW 10 only (tools/depth.py takes no macro). Without --aw, or with 10, nothing changes.
"""
import argparse
import pathlib
import re
import subprocess
import sys
import time

TOOLS = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
import check_repo  # noqa: E402  (its components(), so the two tools agree on what a component is)

ROOT = check_repo.ROOT
LOGS = ROOT / 'build' / 'checks'
LEVELS = ['quick', 'default', 'full']

# The full level's targets after lint and regress, in run order.
FULL_TARGETS = ['mutants', 'coverage', 'perf', 'synth', 'depth', 'fmax']
HEAVY = {'regress', 'mutants', 'coverage', 'perf'}      # these build a Verilator testbench: wait for memory
DEFAULT_AW = 10


def components():
    """The components, found as check_repo.main() finds them."""
    return check_repo.components()


def make_targets(folder):
    """Targets a Makefile defines (None if the folder has no Makefile)."""
    mk = folder / 'Makefile'
    if not mk.exists():
        return None
    found = set()
    for line in mk.read_text().splitlines():
        m = re.match(r'([A-Za-z][\w.-]*(?:\s+[A-Za-z][\w.-]*)*)\s*:(?!=)', line)
        if m:
            found.update(m.group(1).split())
    return found


def takes_aw(folder):
    """True if the folder's Makefile has the line `TAKES_AW := yes` (tools/common.mk then sets AW)."""
    mk = folder / 'Makefile'
    return mk.exists() and re.search(r'^TAKES_AW\s*:=\s*yes\s*$', mk.read_text(), re.M) is not None


def has_pytest(folder):
    return not (folder / 'Makefile').exists() and (folder / 'pytest.ini').exists() \
        and any((folder / 'tests').glob('test_*.py'))


def build_steps(jobs, seed, aw=DEFAULT_AW):
    """Every step of the full level, in run order: dicts with name, level, cmd, cwd, heavy, skip."""
    steps = []
    other_aw = aw != DEFAULT_AW

    def add(name, level, cmd, cwd, heavy=False, skip=None):
        if other_aw and skip is None:
            if cmd[0] != 'make' or not takes_aw(cwd):
                skip = f'does not take AW, the same as at AW {DEFAULT_AW}'
            elif name == 'main-fw':
                skip = 'the firmware does not depend on AW'
            elif cmd[1] == 'depth':
                skip = f'AW {DEFAULT_AW} only (tools/depth.py takes no macro)'
        steps.append(dict(name=name, level=level, cmd=cmd, cwd=cwd, heavy=heavy, skip=skip))

    def make_cmd(target):
        cmd = ['make', target, f'JOBS={jobs}']
        if seed is not None:
            cmd.append(f'SEED={seed}')
        if other_aw:
            cmd.append(f'AW={aw}')
        return cmd

    add('check_repo', 'quick', ['python3', 'tools/check_repo.py'], ROOT)
    folders = [(p.name, p) for p in components()] + [('main', ROOT)]
    for name, folder in folders:                          # lint, pytest
        targets = make_targets(folder)
        if targets is None:
            if has_pytest(folder):
                add(f'{name}-pytest', 'quick', ['python3', '-m', 'pytest', '-q'], folder)
            continue
        add(f'{name}-lint', 'quick', make_cmd('lint'), folder,
            skip=None if 'lint' in targets else 'no lint target')
        if folder == ROOT:
            add('main-fw', 'quick', make_cmd('fw'), folder,
                skip=None if 'fw' in targets else 'no fw target')
            add('main-size-checks', 'quick', make_cmd('size-checks'), folder,
                skip=None if 'size-checks' in targets else 'no size-checks target')
    for name, folder in folders:                          # regress targets
        targets = make_targets(folder)
        if targets is None:
            continue
        # In the main directory `regress` runs the four sets; their own targets are inside it.
        extra = [] if folder == ROOT else sorted(t for t in targets if t.endswith('-regress'))
        for t in ['regress'] + extra:
            add(f'{name}-{t}', 'default', make_cmd(t), folder, heavy=True,
                skip=None if t in targets else f'no {t} target')
    for target in FULL_TARGETS:                           # mutants, coverage, then the measurements
        for name, folder in folders:
            targets = make_targets(folder)
            if targets is None:
                continue
            if target == 'mutants' and folder == ROOT:   # passing runs, so not inside mutants
                add('main-ls-long', 'full', make_cmd('ls-long'), folder, heavy=True,
                    skip=None if 'ls-long' in targets else 'no ls-long target')
            add(f'{name}-{target}', 'full', make_cmd(target), folder, heavy=target in HEAVY,
                skip=None if target in targets else f'no {target} target')
    return steps


def mem_available_gb():
    with open('/proc/meminfo') as f:
        for line in f:
            if line.startswith('MemAvailable:'):
                return int(line.split()[1]) / 1048576
    return float('inf')


def wait_for_memory(need, limit=7200):
    """Wait until `need` GB are available. False if `limit` seconds passed."""
    t0 = time.time()
    shown = 0
    while mem_available_gb() < need:
        if time.time() - t0 > limit:
            return False
        if time.time() - shown >= 60:
            print(f'    waiting for {need:g} GB available, have {mem_available_gb():.1f} GB', flush=True)
            shown = time.time()
        time.sleep(10)
    return True


def run_step(step, min_free, logs):
    log = logs / f'{step["name"]}.log'
    t0 = time.time()
    with open(log, 'w') as f:
        where = step['cwd'].relative_to(ROOT) if step['cwd'] != ROOT else '.'
        f.write(f'$ cd {where} && {" ".join(step["cmd"])}\n')
        f.flush()
        if step['heavy'] and not wait_for_memory(min_free):
            f.write(f'less than {min_free:g} GB available for 2 hours\n')
            return 'FAIL', time.time() - t0
        t0 = time.time()
        try:
            rc = subprocess.run(step['cmd'], cwd=step['cwd'], stdout=f,
                                stderr=subprocess.STDOUT).returncode
        except OSError as e:
            f.write(f'cannot run: {e}\n')
            rc = 127
    return ('pass' if rc == 0 else 'FAIL'), time.time() - t0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--level', choices=LEVELS, default='default')
    ap.add_argument('--seed', type=int, help='passed to every make step as SEED (default: the Makefiles own)')
    ap.add_argument('--jobs', type=int, default=2, help='parallel C++ jobs, passed as JOBS (default 2)')
    ap.add_argument('--only', help='run only steps whose name contains this text')
    ap.add_argument('--list', action='store_true', help='print the steps and exit')
    ap.add_argument('--keep-going', action='store_true',
                    help='run every step; default stops at the first failure')
    ap.add_argument('--min-free-gb', type=float, default=6,
                    help='wait before a heavy step until this much memory is available (default 6)')
    ap.add_argument('--aw', type=int, default=DEFAULT_AW, choices=[10, 11, 12],
                    help='row address bits of the tiles, passed as AW to every make step (default 10)')
    args = ap.parse_args()
    logs = LOGS if args.aw == DEFAULT_AW else ROOT / 'build' / f'aw{args.aw}' / 'checks'
    shown = logs.relative_to(ROOT)

    steps = [s for s in build_steps(args.jobs, args.seed, args.aw)
             if LEVELS.index(s['level']) <= LEVELS.index(args.level)
             and (not args.only or args.only in s['name'])]
    if not steps:
        print(f'no step matches --only {args.only!r} at level {args.level}')
        return 1

    if args.list:
        print(f'{"step":<22} {"level":<8} command')
        for s in steps:
            where = s['cwd'].relative_to(ROOT) if s['cwd'] != ROOT else pathlib.Path('.')
            what = f'skipped: {s["skip"]}' if s['skip'] else f'(cd {where} && {" ".join(s["cmd"])})'
            print(f'{s["name"]:<22} {s["level"]:<8} {what}')
        print(f'{len(steps)} steps at level {args.level}')
        return 0

    logs.mkdir(parents=True, exist_ok=True)
    results = []                                  # (name, result, seconds)
    failed = False
    t_all = time.time()
    for i, s in enumerate(steps, 1):
        if s['skip']:
            results.append((s['name'], 'skipped', 0.0))
            print(f'[{i}/{len(steps)}] {s["name"]}: skipped ({s["skip"]})', flush=True)
            continue
        if failed and not args.keep_going:
            results.append((s['name'], 'not run', 0.0))
            continue
        print(f'[{i}/{len(steps)}] {s["name"]} ...', flush=True)
        result, dt = run_step(s, args.min_free_gb, logs)
        results.append((s['name'], result, dt))
        print(f'    {result}, {dt:.1f} s, log {shown}/{s["name"]}.log', flush=True)
        failed |= result == 'FAIL'
    total = time.time() - t_all

    n = {k: sum(1 for r in results if r[1] == k) for k in ('pass', 'FAIL', 'skipped', 'not run')}
    lines = [f'{"step":<22} {"result":<8} {"seconds":>8}']
    lines += [f'{name:<22} {res:<8} {dt:>8.1f}' for name, res, dt in results]
    at_aw = f', AW {args.aw}' if args.aw != DEFAULT_AW else ''
    lines.append(f'level {args.level}{at_aw}: {len(results)} steps, {n["pass"]} pass, {n["FAIL"]} FAIL, '
                 f'{n["skipped"]} skipped' + (f', {n["not run"]} not run' if n['not run'] else '')
                 + f', {total:.1f} s total')
    table = '\n'.join(lines)
    print('\n' + table)
    (logs / 'summary.txt').write_text(table + '\n')
    return 1 if n['FAIL'] else 0


if __name__ == '__main__':
    sys.exit(main())

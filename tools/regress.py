#!/usr/bin/env python3
"""regress.py: run UVM tests on a built testbench and print one line per test.

    tools/regress.py --bin <simulator binary> [--prog <program file>] [--logs <folder>]
                     [--seed <n>[,<n>...]] [--test-args <test>=<argument> ...] <test> ...
    tools/regress.py --bin src/components/tile/build/isa/uvm/Vtb_isa_top isa_bypass_test isa_random_test

Each test runs as `<binary> +UVM_TESTNAME=<test> +SEED=<seed>` and its full log goes to --logs.
With several seeds (`--seed 1,2,3`) every test runs once per seed, the log is
`<test>_s<seed>.log`, and every run must pass (or, with a flag below, be caught).
In a --test-args argument `{seed}` stands for the run's seed (a file name per test and seed).
The table is read from the log, so a testbench that wants a column filled prints the line for it:

    column      line in the log (printed by the testbench's scoreboard, coverage or driver)
    cycles      simulated cycles  <n>
    lanes ok    lanes passed  <n> / <m>
    mismatch    mismatches  <n>             <- the DUT disagrees with the reference
    (none)      judged  <n>                 <- ends judged at the pins (src/uvm/lanesim/)
    checks      check failures  <n>         <- the design's own checks fired
    SVA         the UVM report summary: errors with an id that ends in _SVA
    cov         coverage  <x>%
    clk/cycle   tile clocks per simulated cycle: <a> running the program, <b> with host I/O

A test passes when UVM reports no errors and the scoreboard checked at least one cycle, or, for a
testbench that judges ends at the pins (`judged`), at least one end. Two flags
flip the meaning, for runs that are supposed to find a problem:
  --expect-bug       the DUT still matches the reference (no mismatch) but the design's checks
                     fire: the design is wrong and the tests caught it
  --expect-mismatch  the DUT disagrees with the reference: the program or the DUT is wrong and
                     the scoreboard caught it. The run must end with UVM's report and no fatal
                     error; it need not have checked a cycle, since a planted bug can stop the
                     DUT before the first one

    tools/regress.py --check-log <log>

checks one log a recipe wrote itself (the perf targets): it passes when the log has UVM's report
summary with UVM_ERROR 0 and UVM_FATAL 0. It prints nothing on a pass and one line on a failure.
"""
import argparse
import os
import re
import subprocess
import sys
import time


def parse(log):
    def num(pattern, default=0):
        m = re.search(pattern, log)
        return int(m.group(1)) if m else default

    ids = dict((k, int(v)) for k, v in re.findall(r'^\[(\w+)\]\s+(\d+)\s*$', log, re.M))
    lanes = re.search(r'lanes passed\s+(\d+) / (\d+)', log)
    failing = re.search(r'failing lanes\s+lane\(lane test@first bad cycle\):(.*)', log)
    return {
        'uvm_errors': num(r'UVM_ERROR :\s*(\d+)', -1),
        'uvm_fatals': num(r'UVM_FATAL :\s*(\d+)', -1),
        'cycles': num(r'simulated cycles\s+(\d+)'),
        'mismatches': num(r'mismatches\s+(\d+)'),
        'judged': num(r'judged\s+(\d+)'),
        'check_fails': num(r'check failures\s+(\d+)'),
        'sva': sum(n for k, n in ids.items() if k.endswith('_SVA')),
        'cov': (lambda m: float(m.group(1)) if m else None)(re.search(r'coverage\s+([\d.]+)%', log)),
        'lanes_passed': f'{lanes.group(1)}/{lanes.group(2)}' if lanes else '?',
        'failing': failing.group(1).strip() if failing else '',
        'by_check': (lambda m: m.group(1).strip() if m else '')(re.search(r'by check, wrong of compared:(.*)', log)),
        'clocks': re.search(r'tile clocks per simulated cycle: ([\d.]+) running the program, ([\d.]+) with host I/O', log),
    }


def check_log(path):
    """0 if the log ends with UVM's report summary and no error or fatal, 1 if not."""
    try:
        with open(path) as f:
            r = parse(f.read())
    except OSError as e:
        print(f'{path}: {e.strerror}')
        return 1
    if r['uvm_errors'] < 0 or r['uvm_fatals'] < 0:
        print(f'{path}: no UVM report summary (the run did not finish)')
        return 1
    if r['uvm_errors'] or r['uvm_fatals']:
        print(f'{path}: UVM_ERROR {r["uvm_errors"]}, UVM_FATAL {r["uvm_fatals"]}')
        return 1
    return 0


def main():
    if len(sys.argv) == 3 and sys.argv[1] == '--check-log':
        return check_log(sys.argv[2])
    ap = argparse.ArgumentParser()
    ap.add_argument('tests', nargs='+')
    ap.add_argument('--bin', required=True)
    ap.add_argument('--prog', help='program file (design-level tests only)')
    ap.add_argument('--logs', default='build/logs')
    ap.add_argument('--seed', default='1', help='one seed, or several separated by commas')
    ap.add_argument('--expect-bug', action='store_true')
    ap.add_argument('--expect-mismatch', action='store_true')
    ap.add_argument('--test-args', action='append', default=[], metavar='TEST=ARG',
                    help='one more argument for one test, e.g. ls_fault_test=+FW=build/fw/ls_fault.hex; {seed} is the seed')
    args = ap.parse_args()
    extra = {}
    for ta in args.test_args:
        test, arg = ta.split('=', 1)
        extra.setdefault(test, []).append(arg)
    seeds = [x for x in args.seed.split(',') if x]
    if not seeds or not all(x.isdigit() for x in seeds):
        ap.error(f'--seed takes a number or numbers separated by commas, not "{args.seed}"')
    os.makedirs(args.logs, exist_ok=True)

    w = max([18] + [len(t) for t in args.tests])    # the test column fits the longest name
    print(f'{"test":<{w}} {"cycles":>6} {"lanes ok":>8} {"mismatch":>8} {"checks":>6} '
          f'{"SVA":>5} {"cov":>6} {"clk/cycle":>9} {"time":>6}  result')
    all_ok = True
    for seed, test in [(x, t) for x in seeds for t in args.tests]:
        if len(seeds) > 1 and test == args.tests[0]:
            print(f'seed {seed}:')
        log_path = os.path.join(args.logs, f'{test}.log' if len(seeds) == 1 else f'{test}_s{seed}.log')
        t0 = time.time()
        with open(log_path, 'w') as f:
            cmd = [args.bin, f'+UVM_TESTNAME={test}', f'+SEED={seed}',
                   f'+verilator+seed+{seed}']
            if args.prog:
                cmd.append(f'+PROG={args.prog}')
            cmd += [a.replace('{seed}', seed) for a in extra.get(test, [])]
            subprocess.run(cmd, stdout=f, stderr=subprocess.STDOUT)
        dt = time.time() - t0
        with open(log_path) as f:
            r = parse(f.read())
        finished = r['uvm_errors'] >= 0 and r['uvm_fatals'] == 0
        ran = finished and (r['cycles'] > 0 or r['judged'] > 0)
        if args.expect_bug:
            ok = ran and r['mismatches'] == 0 and (r['check_fails'] > 0 or r['sva'] > 0)
            verdict = 'BUG CAUGHT' if ok else 'NOT CAUGHT'
        elif args.expect_mismatch:
            ok = finished and r['mismatches'] > 0
            verdict = 'FAULT CAUGHT' if ok else 'NOT CAUGHT'
        else:
            ok = ran and r['uvm_errors'] == 0
            verdict = 'PASS' if ok else 'FAIL'
        all_ok &= ok
        print(f'{test:<{w}} {r["cycles"]:>6} {r["lanes_passed"]:>8} {r["mismatches"]:>8} '
              f'{r["check_fails"]:>6} {r["sva"]:>5} '
              f'{"-" if r["cov"] is None else format(r["cov"], ".1f") + "%":>6} '
              f'{"-" if not r["clocks"] else r["clocks"].group(1) + "+" + format(float(r["clocks"].group(2)) - float(r["clocks"].group(1)), ".1f"):>9} '
              f'{dt:>5.1f}s  {verdict}')
        if r['by_check'] and (args.expect_bug or args.expect_mismatch or not ok):
            print(f'    by check, wrong of compared: {r["by_check"]}')
        if r['failing'] and (args.expect_bug or args.expect_mismatch or not ok):
            print(f'    failing lanes, as lane(lane test@first bad cycle): {r["failing"]}')
        if not (finished if args.expect_mismatch else ran):
            print(f'    the run did not finish cleanly; see {log_path}')
    print(f'logs in {args.logs}/')
    return 0 if all_ok else 1


if __name__ == '__main__':
    sys.exit(main())

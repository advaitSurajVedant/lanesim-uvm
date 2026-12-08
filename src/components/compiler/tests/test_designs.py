"""C12 to C14, C22, C23, the command line of C34, and the two-clock case of C10: whole designs through Yosys and the
compiler (tests/README.md).

Skipped when Yosys is not installed (tools/setup_tools.sh installs it).
"""
import json
import pathlib
import subprocess
import sys

import pytest

from lanesim import compile as comp, emit, isa, model, netlist, split

try:
    netlist.find_yosys()
    HAVE_YOSYS = True
except netlist.CompileError:
    HAVE_YOSYS = False

pytestmark = pytest.mark.skipif(not HAVE_YOSYS, reason='Yosys is not installed')

ROOT = pathlib.Path(__file__).resolve().parents[2]
DESIGNS = ROOT / 'tile' / 'uvm' / 'designs'
MAC = pathlib.Path(__file__).resolve().parent / 'designs' / 'mac'
CASES = {
    'acc':         ('acc',         ['acc/acc.v']),
    'acc_checked': ('acc_checked', ['acc/acc.v', 'acc/acc_checked.v']),
    'acc_bug':     ('acc_checked', ['acc_bug/acc.v', 'acc/acc_checked.v']),
    'mac12':       ('mac12',       [MAC / 'mac.v', MAC / 'mac12.v']),   # 12-bit multiply-accumulate
}


def build(case, out):
    top, files = CASES[case]
    srcs = [str(DESIGNS / f) for f in files]
    nl = netlist.load(netlist.synthesize(srcs, top, str(out)), top)
    return nl, comp.compile_netlist(nl), srcs


@pytest.mark.parametrize('case', CASES)
def test_design_compiles_and_matches_its_netlist(case, tmp_path):
    nl, prog, _ = build(case, tmp_path)
    assert isa.decode(prog.words[-1])[0] == isa.OP_EDGE
    assert comp.bank_violations(prog.words) == []
    assert model.check(nl, prog, cycles=200) == []


def test_the_accumulator_has_its_4_flip_flops(tmp_path):
    _, prog, _ = build('acc', tmp_path)
    assert prog.n_flops == 4                           # the 4-bit sum register


def test_output_files(tmp_path):
    _, prog, srcs = build('acc_checked', tmp_path)
    emit.write_all(prog, str(tmp_path), srcs)
    lines = (tmp_path / 'prog.hex').read_text().split()
    assert len(lines) == len(prog.words)
    assert all(len(line) == isa.WORD_HEX_DIGITS for line in lines)
    assert [int(line, 16) for line in lines] == prog.words
    meta = json.loads((tmp_path / 'map.json').read_text())
    assert meta['ff_base'] == prog.ff_base and meta['instructions'] == len(prog.words)
    assert meta['latency'] == prog.latency == comp.DEFAULT_LATENCY
    assert f'localparam int    LATENCY    = {prog.latency};' in (tmp_path / 'design_map_pkg.sv').read_text()
    assert [p['name'] for p in meta['inputs']] == [name for name, _ in prog.inputs]
    for name in ('prog.lst', 'program.json', 'design_map_pkg.sv', 'ref_lanes.sv'):
        assert (tmp_path / name).stat().st_size > 0


def test_command_line(tmp_path):
    top, files = CASES['acc']
    r = subprocess.run([sys.executable, str(ROOT / 'compiler' / 'lsc.py'), '--top', top,
                        '--out', str(tmp_path)] + [str(DESIGNS / f) for f in files],
                       capture_output=True, text=True)
    assert r.returncode == 0, r.stdout + r.stderr
    assert 'bank check passed' in r.stdout and 'check passed: program matches' in r.stdout


def test_two_clocks_are_refused(tmp_path):
    src = tmp_path / 'two_clocks.v'
    src.write_text('module two_clocks (input wire clk_a, input wire clk_b, input wire d,\n'
                   '                   output reg qa, output reg qb);\n'
                   '  always @(posedge clk_a) qa <= d;\n'
                   '  always @(posedge clk_b) qb <= qa;\n'
                   'endmodule\n')
    with pytest.raises(netlist.CompileError, match='clocks'):
        netlist.load(netlist.synthesize([str(src)], 'two_clocks', str(tmp_path)), 'two_clocks')


# ---- Split over tiles (C22, C23) ---------------------------------------------------------------
SPLITS = {2: 20, 3: 16}            # tiles -> --tile-instr that makes the accumulator need them all


@pytest.mark.parametrize('tiles', SPLITS)
def test_design_split_over_tiles_matches_its_netlist(tiles, tmp_path):
    nl, _, _ = build('acc_checked', tmp_path)
    cp = split.split(nl, tiles, instr=SPLITS[tiles])
    assert all(len(p.prog.words) > 1 for p in cp.parts)             # every tile has work
    assert all(comp.bank_violations(p.prog.words) == [] for p in cp.parts)
    assert split.table_violations(cp) == []
    assert split.check(nl, cp, cycles=200) == []


def test_split_output_files(tmp_path):
    nl, _, srcs = build('acc_checked', tmp_path)
    cp = split.split(nl, 3, instr=SPLITS[3])
    split.write_all(cp, str(tmp_path), srcs)
    for k in range(3):
        words = (tmp_path / f'tile{k}' / 'prog.hex').read_text().split()
        assert [int(w, 16) for w in words] == cp.parts[k].prog.words
        assert not (tmp_path / f'tile{k}' / 'ref_lanes.sv').exists()
    lines = (tmp_path / 'xchg.hex').read_text().split()
    assert [int(x, 16) for x in lines] == [e.word() for e in cp.entries]
    assert all(len(x) == split.XCHG_HEX_DIGITS for x in lines)
    meta = json.loads((tmp_path / 'map.json').read_text())
    assert meta['tiles'] == 3 and len(meta['xchg']) == len(cp.entries)
    assert meta['stalls'] == cp.stalls and meta['latency'] == comp.DEFAULT_LATENCY
    pkg = (tmp_path / 'cluster_map_pkg.sv').read_text()
    assert 'package cluster_map_pkg;' in pkg and 'localparam int    TILES      = 3;' in pkg
    assert f'localparam int    LATENCY    = {comp.DEFAULT_LATENCY};' in pkg
    assert 'export cluster_map_pkg::*;' in pkg
    assert 'acc_checked u_dut' in (tmp_path / 'ref_lanes.sv').read_text()


def test_command_line_split(tmp_path):
    top, files = CASES['acc_checked']
    r = subprocess.run([sys.executable, str(ROOT / 'compiler' / 'lsc.py'), '--top', top,
                        '--out', str(tmp_path), '--tiles', '3', '--tile-instr', '16']
                       + [str(DESIGNS / f) for f in files], capture_output=True, text=True)
    assert r.returncode == 0, r.stdout + r.stderr
    for line in ('bank check passed', 'table check passed', 'check passed: the cluster matches'):
        assert line in r.stdout


def test_command_line_refuses_a_design_too_big_for_the_cluster(tmp_path):
    top, files = CASES['acc_checked']
    r = subprocess.run([sys.executable, str(ROOT / 'compiler' / 'lsc.py'), '--top', top,
                        '--out', str(tmp_path), '--tiles', '2', '--tile-instr', '12']
                       + [str(DESIGNS / f) for f in files], capture_output=True, text=True)
    assert r.returncode == 1 and 'the cluster has 2' in r.stderr


def test_command_line_refuses_a_table_deeper_than_xchg_depth(tmp_path):
    top, files = CASES['acc_checked']
    def run(depth, out):
        return subprocess.run([sys.executable, str(ROOT / 'compiler' / 'lsc.py'), '--top', top,
                               '--out', str(out), '--tiles', '2', '--tile-instr', '20',
                               '--check-cycles', '0', '--xchg-depth', str(depth)]
                              + [str(DESIGNS / f) for f in files], capture_output=True, text=True)
    r = run(1024, tmp_path / 'ok')
    assert r.returncode == 0, r.stdout + r.stderr
    need = len((tmp_path / 'ok' / 'xchg.hex').read_text().split())
    assert need > 1
    assert run(need, tmp_path / 'limit').returncode == 0                  # at the limit
    r = run(need - 1, tmp_path / 'over')
    assert r.returncode == 1
    assert f'needs {need} exchange entries; the table holds {need - 1}' in r.stderr

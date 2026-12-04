"""C12 to C14, and the two-clock case of C10: whole designs through Yosys and the compiler
(tests/README.md).

Skipped when Yosys is not installed (tools/setup_tools.sh installs it).
"""
import json
import pathlib
import subprocess
import sys

import pytest

from lanesim import compile as comp, emit, isa, model, netlist

try:
    netlist.find_yosys()
    HAVE_YOSYS = True
except netlist.CompileError:
    HAVE_YOSYS = False

pytestmark = pytest.mark.skipif(not HAVE_YOSYS, reason='Yosys is not installed')

ROOT = pathlib.Path(__file__).resolve().parents[2]
DESIGNS = ROOT / 'tile' / 'uvm' / 'designs'
CASES = {
    'acc':         ('acc',         ['acc/acc.v']),
    'acc_checked': ('acc_checked', ['acc/acc.v', 'acc/acc_checked.v']),
    'acc_bug':     ('acc_checked', ['acc_bug/acc.v', 'acc/acc_checked.v']),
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

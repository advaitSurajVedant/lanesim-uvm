"""scale.py: the size measurement (README.md, Measured size) runs and its numbers hold together."""
import pytest

import scale
from lanesim import netlist

try:
    netlist.find_yosys()
    HAVE_YOSYS = True
except netlist.CompileError:
    HAVE_YOSYS = False

pytestmark = pytest.mark.skipif(not HAVE_YOSYS, reason='Yosys is not installed')


def test_two_copies_split_and_copy_rows(tmp_path):
    r = scale.measure(2, tiles=16, rows=1024, instr=1024, latency=4, out=str(tmp_path))
    assert r['fits'] and r['tiles'] == 2 and r['entries'] > 0
    assert r['luts_run'] >= r['luts'] and r['rows_max'] <= 1024
    assert r['luts_min'] <= r['luts_max'] <= r['luts_run']
    assert r['clocks'] == r['longest'] + r['entries'] + r['stalls'] + scale.RUN_EXTRA


def test_too_large_says_why(tmp_path):
    r = scale.measure(1, tiles=2, rows=256, instr=1024, latency=4, out=str(tmp_path))
    assert not r['fits'] and 'tile' in r['why']

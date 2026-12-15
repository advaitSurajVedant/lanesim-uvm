"""scale.py: the size measurement (README.md, Measured size) runs and its numbers hold together."""
import scale
from conftest import requires_yosys
from lanesim import compile as comp, isa, split

pytestmark = requires_yosys

TILES = 1 << split.TILE_BITS                     # scale.py's default --tiles, the most a cluster has


def test_two_copies_split_and_copy_rows(tmp_path):
    r = scale.measure(2, tiles=TILES, rows=isa.ROWS, instr=isa.ROWS, latency=comp.DEFAULT_LATENCY,
                      out=str(tmp_path))
    assert r['fits'] and r['tiles'] == 2 and r['entries'] > 0
    assert r['luts_run'] >= r['luts'] and r['rows_max'] <= isa.ROWS
    assert r['luts_min'] <= r['luts_max'] <= r['luts_run']
    assert r['clocks'] == r['longest'] + r['entries'] + r['stalls'] + scale.RUN_EXTRA


def test_too_large_says_why(tmp_path):
    r = scale.measure(1, tiles=2, rows=isa.ROWS // 4, instr=isa.ROWS, latency=comp.DEFAULT_LATENCY,
                      out=str(tmp_path))
    assert not r['fits'] and 'tile' in r['why']

"""What the tests share: the paths they read, whether Yosys is there, and the reading of a package's
localparam. The test files that share these import from here; pytest also loads it before any test."""
import pathlib
import re

import pytest

from lanesim import netlist

ROOT = pathlib.Path(__file__).resolve().parents[2]       # src/components
DESIGNS = ROOT / 'tile' / 'uvm' / 'designs'
LSC = ROOT / 'compiler' / 'lsc.py'
TILE_PKG = ROOT / 'tile' / 'rtl' / 'tile_pkg.sv'
CLUSTER_PKG = ROOT / 'cluster' / 'rtl' / 'cluster_pkg.sv'

try:
    netlist.find_yosys()
    HAVE_YOSYS = True
except netlist.CompileError:
    HAVE_YOSYS = False

requires_yosys = pytest.mark.skipif(not HAVE_YOSYS, reason='Yosys is not installed')


def localparam(text, name):
    """The expression of `localparam int <name> = <expression>;` in a package's text."""
    return re.search(rf'localparam int {name}\s*=\s*([^;]+);', text).group(1)

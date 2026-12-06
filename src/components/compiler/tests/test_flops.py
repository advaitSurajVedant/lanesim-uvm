"""C29 to C32: the flip-flop map and the reference's flip-flops by name (tests/README.md).

The map must say where every flip-flop lives (home tile and row) and where every mailbox copy of
it is, so a testbench can compare a tile's rows with the original RTL. ref_lanes.sv must give
each flip-flop's value by its RTL name (ff_vec). The first tests use hand-built and random
netlists; the last ones run Yosys, and Verilator on ref_lanes.sv, and skip without them.
"""
import json
import pathlib
import random
import re
import shutil
import subprocess

import pytest

from lanesim import compile as comp, emit, isa, model, netlist, split
from netgen import TT_AND2, TT_XOR2, make, random_netlist

A, B, Y, Y2, Q, Q2 = 10, 11, 12, 13, 20, 21
DESIGNS = pathlib.Path(__file__).resolve().parent / 'designs' / 'ranges'
ACC = pathlib.Path(__file__).resolve().parents[2] / 'tile' / 'uvm' / 'designs' / 'acc'

try:
    netlist.find_yosys()
    HAVE_YOSYS = True
except netlist.CompileError:
    HAVE_YOSYS = False
HAVE_VERILATOR = shutil.which('verilator') is not None


def current(tile_model, row):
    """The current value of the flip-flop pair at `row`, by the tile's bank rule (nb = 0)."""
    return tile_model.read((row, 0))


def check_rows_follow_the_netlist(nl, cp, cycles=20, seed=1, lanes=64):
    """Run the cluster model and the netlist model side by side. Before the first cycle and after
    every cycle, each flip-flop's current row on its home tile, and each mailbox copy of it,
    holds the netlist's value of that flip-flop."""
    rng = random.Random(seed)
    cm, ref = split.ClusterModel(cp, lanes), model.NetlistModel(nl, lanes)
    for (t, f), v in cp.init:
        cm.write(t, f, cm.mask if v else 0)
    for c in range(cycles + 1):
        for k, f in enumerate(cp.flops):
            want = ref.q[nl.flops[k].q]
            assert current(cm.tiles[f['tile']], f['row']) == want, (c, k)
        for b in cp.mailboxes:
            assert cm.read(b['tile'], (b['row'], 0)) == ref.q[nl.flops[b['flop']].q], (c, b)
        inputs = {name: [rng.getrandbits(lanes) for _ in bits] for name, bits in cp.inputs}
        for name, bits in cp.inputs:
            for where, v in zip(bits, inputs[name]):
                for t, f in where:
                    cm.write(t, f, v)
        cm.run()
        ref.cycle(inputs)


def swap_pair():
    """Two flip-flops that read each other: q <= q2 ^ a, q2 <= q & b."""
    nl = make(inputs=[('a', [A]), ('b', [B])],
              luts=[(TT_XOR2, [Q2, A], Y), (TT_AND2, [Q, B], Y2)],
              flops=[(Y, Q, 1), (Y2, Q2, 0)],
              outputs=[('q', [Q]), ('q2', [Q2])])
    return nl


def test_the_map_lists_every_flip_flop_on_its_home_tile_and_every_mailbox_copy():
    nl = swap_pair()
    cp = split.split(nl, 2, instr=2)
    assert [(f['tile'], f['init']) for f in cp.flops] == [(0, 1), (1, 0)]
    for f, p in zip(cp.flops, cp.parts):
        assert f['row'] >= p.prog.ff_base and f['row'] % 2 == 0
    assert sorted((b['flop'], b['tile']) for b in cp.mailboxes) == [(0, 1), (1, 0)]
    for b in cp.mailboxes:                       # the row an exchange entry fills
        assert any(e.flop == b['flop'] and e.dst_tile == b['tile'] and e.dst == (b['row'], 0)
                   for e in cp.entries)
    check_rows_follow_the_netlist(nl, cp)


@pytest.mark.parametrize('seed', range(40))
def test_random_splits_keep_every_flip_flop_and_mailbox_where_the_map_says(seed):
    rng = random.Random(seed)
    nl = random_netlist(rng, seed)
    try:
        cp = split.split(nl, 16, rows=rng.randint(64, 96), instr=rng.randint(32, 64))
    except netlist.CompileError:
        pytest.skip('one cone does not fit a tile this small')
    assert len(cp.flops) == len(nl.flops)
    assert len(cp.mailboxes) == sum(len(p.mailboxes) for p in cp.parts) == len(cp.entries)
    check_rows_follow_the_netlist(nl, cp, cycles=10, seed=seed)


def test_one_tile_lists_every_flip_flop_and_no_mailbox():
    rng = random.Random(7)
    nl = random_netlist(rng, 7)
    prog = comp.compile_netlist(nl)
    assert prog.mailboxes == [] and len(prog.flops) == len(nl.flops)
    tile, ref = model.TileModel(prog.ff_base, 64), model.NetlistModel(nl, 64)
    for f, v in prog.init:
        tile.write(f, tile.mask if v else 0)
    for c in range(10):
        for k, f in enumerate(prog.flops):
            assert f['tile'] == 0 and current(tile, f['row']) == ref.q[nl.flops[k].q], (c, k)
        inputs = {name: [rng.getrandbits(64) for _ in fields] for name, fields in prog.inputs}
        for name, fields in prog.inputs:
            for f, v in zip(fields, inputs[name]):
                tile.write(f, v)
        tile.run(prog.words)
        ref.cycle(inputs)


def named_pair(names):
    nl = swap_pair()
    nl.names = {Q: names[0], Q2: names[1]}
    nl.rtl_names = {n: v for n, v in nl.names.items() if not v.startswith('$')}
    return nl


@pytest.mark.parametrize('name,compared', [
    ('valid', True), ('old_in[3]', True), ('u_acc.sum[2]', True), ('gen[1].r[0]', True),
    ('a$b', True), ('$abc$12$n7', False), ('9lives', False), ('x[3][2]', True),
    ('weird name', False), ('m[3:0]', False),
])
def test_a_flip_flop_gets_a_reference_only_with_a_public_rtl_name(name, compared, tmp_path):
    nl = named_pair([name, 'other'])
    prog = comp.compile_netlist(nl)
    assert (prog.flops[0]['ref'] is not None) == compared
    emit.write_all(prog, str(tmp_path), ['t.v'])
    ref = (tmp_path / 'ref_lanes.sv').read_text()
    pkg = (tmp_path / 'design_map_pkg.sv').read_text()
    meta = json.loads((tmp_path / 'map.json').read_text())
    if compared:
        assert f'assign ff_vec[i][0] = u_dut.{name};' in ref
    else:
        assert "assign ff_vec[i][0] = 1'b0;" in ref
    assert 'assign ff_vec[i][1] = u_dut.other;' in ref
    assert re.search(r"localparam bit FF_CMP  \[2\] = '\{1'b%d, 1'b1\};" % compared, pkg)
    assert f'localparam int N_FF_CMP = {1 + compared};' in pkg
    assert [f['compared'] for f in meta['flops']] == [compared, True]
    assert meta['mailboxes'] == []


def test_the_packages_hold_the_flip_flops_and_mailboxes_of_a_split(tmp_path):
    nl = named_pair(['q', 'q2'])
    cp = split.split(nl, 2, instr=2)
    split.write_all(cp, str(tmp_path), ['t.v'])
    pkg = (tmp_path / 'cluster_map_pkg.sv').read_text()
    meta = json.loads((tmp_path / 'map.json').read_text())
    rows = [f['row'] for f in cp.flops]
    assert f"localparam int FF_ROW  [2] = '{{{rows[0]}, {rows[1]}}};" in pkg
    assert "localparam int FF_TILE [2] = '{0, 1};" in pkg
    assert 'localparam int N_MBOX   = 2;' in pkg
    assert '0: return "q";' in pkg and '1: return "q2";' in pkg
    assert [(f['name'], f['tile'], f['row']) for f in meta['flops']] == [('q', 0, rows[0]), ('q2', 1, rows[1])]
    assert meta['mailboxes'] == cp.mailboxes
    for k in range(2):
        assert f'assign ff_vec[i][{k}] = u_dut.{["q", "q2"][k]};' in (tmp_path / 'ref_lanes.sv').read_text()


# ---- With Yosys, and Verilator ------------------------------------------------------------------
def compile_design(top, srcs, out):
    nl = netlist.load(netlist.synthesize([str(s) for s in srcs], top, str(out)), top)
    prog = comp.compile_netlist(nl)
    emit.write_all(prog, str(out), [str(s) for s in srcs])
    return nl, prog


@pytest.mark.skipif(not HAVE_YOSYS, reason='Yosys is not installed')
def test_names_take_the_index_the_rtl_declares(tmp_path):
    nl, prog = compile_design('ranges', [DESIGNS / 'ranges.v'], tmp_path)
    names = sorted(f['ref'] for f in prog.flops)
    assert names == sorted([f'r[{i}]' for i in range(4, 8)] + [f'u[{i}]' for i in range(4)]
                           + ['u_sub.hist[0]', 'u_sub.hist[1]'])
    assert {f['ref']: f['init'] for f in prog.flops}['u_sub.hist[1]'] == 1


TB = """
module tb;
  import design_map_pkg::*;
  localparam int L = 4, C = 24;
  logic            clk = 1'b0;
  logic [N_IN-1:0] in_vec [L];
  wire [N_OUT-1:0] out_vec [L];
  logic [N_IN-1:0] stim [L * C];
  ref_lanes #(.LANES(L)) u (.clk(clk), .in_vec(in_vec), .out_vec(out_vec));
  initial begin
    $readmemh("stim.hex", stim);
    for (int i = 0; i < L; i++) $display("ff %0d %0d %h", 0, i, u.ff_vec[i]);
    for (int c = 0; c < C; c++) begin
      for (int i = 0; i < L; i++) in_vec[i] = stim[c * L + i];
      #1 clk = 1'b1;
      #1 clk = 1'b0;
      for (int i = 0; i < L; i++) $display("ff %0d %0d %h", c + 1, i, u.ff_vec[i]);
    end
    $finish;
  end
endmodule
"""


def verilate(tmp_path, srcs, extra=()):
    (tmp_path / 'tb.sv').write_text(TB)
    cmd = ['verilator', '--binary', '-Wno-fatal', '-Werror-USERFATAL', '--top-module', 'tb',
           '-Mdir', str(tmp_path / 'obj'), str(tmp_path / 'design_map_pkg.sv')] + \
          [str(s) for s in srcs] + [str(tmp_path / 'ref_lanes.sv'), str(tmp_path / 'tb.sv')] + list(extra)
    return subprocess.run(cmd, capture_output=True, text=True, cwd=tmp_path)


@pytest.mark.skipif(not (HAVE_YOSYS and HAVE_VERILATOR), reason='needs Yosys and Verilator')
@pytest.mark.parametrize('case', ['ranges', 'acc_checked'])
def test_ff_vec_in_verilator_follows_the_netlist_flip_flop_by_flip_flop(case, tmp_path):
    top, srcs = {'ranges': ('ranges', [DESIGNS / 'ranges.v']),
                 'acc_checked': ('acc_checked', [ACC / 'acc.v', ACC / 'acc_checked.v'])}[case]
    nl, prog = compile_design(top, srcs, tmp_path)
    n_in = sum(len(p.bits) for p in nl.inputs)
    rng = random.Random(3)
    lanes, cycles = 4, 24
    stim = [[rng.getrandbits(n_in) for _ in range(lanes)] for _ in range(cycles)]
    (tmp_path / 'stim.hex').write_text(''.join(f'{v:x}\n' for row in stim for v in row))
    r = verilate(tmp_path, srcs)
    assert r.returncode == 0, r.stdout[-2000:] + r.stderr[-2000:]
    run = subprocess.run([str(tmp_path / 'obj' / 'Vtb')], capture_output=True, text=True, cwd=tmp_path)
    got = {(int(c), int(i)): int(v, 16) for c, i, v in re.findall(r'^ff (\d+) (\d+) ([0-9a-f]+)$',
                                                                   run.stdout, re.M)}
    ref = model.NetlistModel(nl, lanes)
    for c in range(cycles + 1):
        for k, f in enumerate(nl.flops):
            want = ref.q[f.q]
            for i in range(lanes):
                assert (got[(c, i)] >> k) & 1 == (want >> i) & 1, (c, i, prog.flops[k]['name'])
        if c == cycles:
            break
        inputs, pos = {}, 0
        for p in nl.inputs:
            inputs[p.name] = [sum(((stim[c][i] >> (pos + b)) & 1) << i for i in range(lanes))
                              for b in range(len(p.bits))]
            pos += len(p.bits)
        ref.cycle(inputs)


@pytest.mark.skipif(not (HAVE_YOSYS and HAVE_VERILATOR), reason='needs Yosys and Verilator')
def test_a_name_that_is_not_one_bit_in_the_rtl_stops_the_build_with_the_name(tmp_path):
    nl, prog = compile_design('packed2d', [DESIGNS / 'packed2d.v'], tmp_path)
    (tmp_path / 'stim.hex').write_text('0\n')
    r = verilate(tmp_path, [DESIGNS / 'packed2d.v'])
    assert r.returncode != 0
    assert re.search(r'ref_lanes: flip-flop \d+, u_dut\.m\[\d\], is not one bit in the RTL', r.stdout + r.stderr)

"""Step 3 of the compiler: write the program and its map in the forms each consumer needs.

  prog.hex             one instruction per line in hex digits of whole bytes, $readmemh: 20 digits
                       (80 bits, top 5 unused) at AW = 10, isa.WORD_HEX_DIGITS
  prog.lst             the same program, readable, with signal names
  map.json             the AW, rows of every input and output bit, ff_base, rows to initialise
  program.json         the program as data (every instruction, every used row), for tools such as
                       src/components/compiler/docgen.py
  design_map_pkg.sv    the map as SystemVerilog constants, for the UVM testbench
  ref_lanes.sv         LANES copies of the original RTL, for comparing against a normal simulator,
                       and ff_vec: every flip-flop of every lane by name
  image.hex            the image: the whole design as 32-bit words for the CPU in lanesim (image.py)
"""
import json
import os
import re
from . import image, isa


def _ident(name):
    return re.sub(r'\W', '_', name)


def _bits(ports):
    """Flatten [(name, [fields])] into [(bit name, field, port name, bit index)]."""
    out = []
    for name, fields in ports:
        for i, f in enumerate(fields):
            out.append((name if len(fields) == 1 else f'{name}[{i}]', f, name, i))
    return out


def write_all(prog, out_dir, srcs, with_image=True, sizes=None):
    """Every output file of a single-tile program. with_image=False: no image.hex (a tile's share
    of a split design, whose image is the cluster's). sizes: the image's sizes word
    (image.sizes_word), by default the default machine's with 1 tile. The image is built first: a
    design it refuses writes no file."""
    words = image.from_program(prog, sizes) if with_image else None
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, 'prog.hex'), 'w') as f:
        for w in prog.words:
            f.write(f'{w:0{isa.WORD_HEX_DIGITS}x}\n')

    with open(os.path.join(out_dir, 'prog.lst'), 'w') as f:
        f.write(f'// {prog.top}: {prog.n_luts} LUTs + {prog.n_buffers} copies in {prog.levels} '
                f'levels, {prog.n_flops} flip-flops, {len(prog.words)} instructions\n')
        consts = ('0-7 = constants (even 0, odd 1, one pair per bank; bank = addr[2:1])'
                  if prog.banks == 4 else '0 = const 0, 1 = const 1')
        f.write(f'// rows: {consts}, ff_base = {prog.ff_base}, '
                f'{prog.rows_used} rows used; "n" marks nb = 1 (a flip-flop\'s next value)\n')
        for name, fields in prog.inputs:
            f.write(f'// input  {name:<10s} rows {[a for a, _ in fields]}\n')
        for name, fields in prog.outputs:
            f.write(f'// output {name:<10s} read after EDGE at {fields}\n')
        f.write('//\n//   #  level  op   table  sources (row:signal)                     -> dst  computes\n')
        f.write('\n'.join(prog.listing) + '\n')

    meta = {
        'top': prog.top, 'clock': prog.clock, 'aw': isa.AW, 'ff_base': prog.ff_base, 'latency': prog.latency,
        'rows_used': prog.rows_used, 'instructions': len(prog.words), 'levels': prog.levels,
        'luts': prog.n_luts, 'copies': prog.n_buffers, 'flops': prog.n_flops,
        'inputs': [{'name': n, 'fields': fs} for n, fs in prog.inputs],
        'outputs': [{'name': n, 'fields': fs} for n, fs in prog.outputs],
        'init': [[a, nb, v] for (a, nb), v in prog.init],
        'flops': flops_json(prog.flops),
        'mailboxes': prog.mailboxes,
    }
    with open(os.path.join(out_dir, 'map.json'), 'w') as f:
        json.dump(meta, f, indent=2)

    with open(os.path.join(out_dir, 'program.json'), 'w') as f:
        json.dump({'top': prog.top, 'ff_base': prog.ff_base, 'rows': prog.rows,
                   'steps': prog.steps}, f, indent=1)

    _write_map_pkg(prog, os.path.join(out_dir, 'design_map_pkg.sv'), srcs)
    _write_ref_lanes(prog, os.path.join(out_dir, 'ref_lanes.sv'))
    if with_image:
        image.write(words, out_dir)


def flops_json(flops):
    """The map.json form of the flip-flop list: name, home tile, row, starting value, compared."""
    return [{'name': f['name'], 'tile': f['tile'], 'row': f['row'], 'init': f['init'],
             'compared': f['ref'] is not None} for f in flops]


def not_compared(flops):
    """Flip-flops ref_lanes.sv has no reference for."""
    return [f['name'] for f in flops if f['ref'] is None]


def _arr(values):
    """An SV array literal of at least one element."""
    return "'{" + ', '.join(str(v) for v in (values or [0])) + '}'


def _bits1(values):
    return ["1'b%d" % int(v) for v in values]


def flop_lines(flops, mailboxes):
    """The flip-flop and mailbox constants of design_map_pkg and cluster_map_pkg."""
    n, m = len(flops), len(mailboxes)
    sn, sm = max(n, 1), max(m, 1)
    L = ['',
         '  // Every flip-flop of the netlist, in netlist order: home tile, the first row of its pair',
         "  // (the current value is that row or the next, by the tile's bank rule), starting value,",
         '  // and whether ref_lanes.sv has its value in ff_vec (FF_CMP).',
         '  localparam int N_FF     = %d;' % n,
         '  localparam int N_FF_CMP = %d;' % sum(f['ref'] is not None for f in flops),
         '  localparam int FF_TILE [%d] = %s;' % (sn, _arr([f['tile'] for f in flops])),
         '  localparam int FF_ROW  [%d] = %s;' % (sn, _arr([f['row'] for f in flops])),
         '  localparam bit FF_INIT [%d] = %s;' % (sn, _arr(_bits1([f['init'] for f in flops]))),
         '  localparam bit FF_CMP  [%d] = %s;' % (sn, _arr(_bits1([f['ref'] is not None for f in flops]))),
         '  // Every mailbox copy: flip-flop MBOX_FF[i] is copied into row MBOX_ROW[i] of tile MBOX_TILE[i]',
         '  localparam int N_MBOX   = %d;' % m,
         '  localparam int MBOX_FF   [%d] = %s;' % (sm, _arr([b['flop'] for b in mailboxes])),
         '  localparam int MBOX_TILE [%d] = %s;' % (sm, _arr([b['tile'] for b in mailboxes])),
         '  localparam int MBOX_ROW  [%d] = %s;' % (sm, _arr([b['row'] for b in mailboxes])),
         '',
         '  function automatic string ff_name(int k);',
         '    case (k)']
    L += ['      %d: return "%s";' % (k, f['name']) for k, f in enumerate(flops)]
    L += ['      default: return "?";', '    endcase', '  endfunction']
    return L


def sv_field(f):
    """A row field (an int, isa.field()) as a SystemVerilog literal of RW bits: 11'h7ff at AW = 10."""
    return f"{isa.RW}'h{f:0{(isa.RW + 3) // 4}x}"


def _sv_fields(fields):
    return "'{" + ', '.join(sv_field(isa.field(a, nb)) for a, nb in fields) + '}'


def _write_map_pkg(prog, path, srcs):
    ins, outs = _bits(prog.inputs), _bits(prog.outputs)
    init_fields = [f for f, _ in prog.init]
    init_vals = [v for _, v in prog.init]
    L = []
    L.append(f'// Generated by lsc.py from {", ".join(srcs)} (top: {prog.top}). '
             'Do not edit.')
    L.append('// The testbench uses these constants to load the program, drive inputs and read')
    L.append('// outputs. Row fields are {nb, addr}, exactly as the tile\'s host port takes them.')
    L.append('package design_map_pkg;')
    L.append(f'  localparam string DESIGN_TOP = "{prog.top}";')
    L.append(f'  localparam int    FF_BASE    = {prog.ff_base};')
    L.append(f'  localparam int    N_INSTR    = {len(prog.words)};')
    L.append(f'  localparam int    LATENCY    = {prog.latency};   // every read at least this many slots after its write')
    L.append(f'  localparam int    ROWS_USED  = {prog.rows_used};')
    L.append(f'  localparam int    N_IN       = {len(ins)};   // input bits per lane')
    L.append(f'  localparam int    N_OUT      = {len(outs)};   // output bits per lane')
    L.append(f'  localparam int    N_INIT     = {len(init_fields)};')
    L.append('')
    L.append('  // Row field of each input bit, in the order of the per-lane input vector')
    L.append(f'  localparam logic [{isa.RW - 1}:0] IN_FIELD   [N_IN]   = {_sv_fields([f for _, f, _, _ in ins])};')
    L.append('  // Row field to read for each output bit after EDGE (gives the pre-edge value)')
    L.append(f'  localparam logic [{isa.RW - 1}:0] OUT_FIELD  [N_OUT]  = {_sv_fields([f for _, f, _, _ in outs])};')
    L.append('  // Rows to write before the first cycle: constants and both banks of every flip-flop')
    L.append(f'  localparam logic [{isa.RW - 1}:0] INIT_FIELD [N_INIT] = {_sv_fields(init_fields)};')
    L.append("  localparam bit          INIT_VALUE [N_INIT] = '{" +
             ', '.join(f"1'b{v}" for v in init_vals) + '};')
    L.append('')
    L.append('  // Where each port sits in the per-lane vectors')
    pos = 0
    for name, fields in prog.inputs:
        L.append(f'  localparam int IN_{_ident(name)}_LSB = {pos}, IN_{_ident(name)}_W = {len(fields)};')
        pos += len(fields)
    pos = 0
    for name, fields in prog.outputs:
        L.append(f'  localparam int OUT_{_ident(name)}_LSB = {pos}, OUT_{_ident(name)}_W = {len(fields)};')
        pos += len(fields)
    L.append('')
    L.append('  function automatic string in_bit_name(int k);')
    L.append('    case (k)')
    for k, (bname, _, _, _) in enumerate(ins):
        L.append(f'      {k}: return "{bname}";')
    L.append('      default: return "?";')
    L.append('    endcase')
    L.append('  endfunction')
    L.append('')
    L.append('  function automatic string out_bit_name(int k);')
    L.append('    case (k)')
    for k, (bname, _, _, _) in enumerate(outs):
        L.append(f'      {k}: return "{bname}";')
    L.append('      default: return "?";')
    L.append('    endcase')
    L.append('  endfunction')
    L += flop_lines(prog.flops, prog.mailboxes)
    L.append('')
    L.append('  // Outputs whose name starts with "fail" are checks compiled into the design:')
    L.append('  // a 1 means a rule broke in that lane in that cycle.')
    L.append('  function automatic bit out_bit_is_check(int k);')
    checks = [k for k, (_, _, pname, _) in enumerate(outs) if pname.startswith('fail')]
    if checks:
        L.append(f'    return k inside {{{", ".join(str(k) for k in checks)}}};')
    else:
        L.append('    return 1\'b0;')
    L.append('  endfunction')
    L.append('endpackage')
    with open(path, 'w') as f:
        f.write('\n'.join(L) + '\n')


def _write_ref_lanes(prog, path):
    flops = prog.flops
    L = []
    L.append(f'// Generated by lsc.py. Do not edit.')
    L.append(f'// LANES copies of {prog.top}, each driven by one lane\'s input bits, so a normal')
    L.append('// simulator produces the answers the tile must match, lane by lane.')
    L.append('//')
    L.append('// ff_vec[i][k] is flip-flop k (netlist order, design_map_pkg::ff_name) of lane i, read by')
    L.append('// its name in the RTL; 0 for a flip-flop with no such name (FF_CMP = 0). An internal')
    L.append('// wire, not a port. A name that is not one bit in the RTL stops the build here.')
    L.append('module ref_lanes')
    L.append('  import design_map_pkg::*;')
    L.append('#(parameter int LANES = 64) (')
    L.append('  input  logic             clk,')
    L.append('  input  logic [N_IN-1:0]  in_vec  [LANES],')
    L.append('  output wire  [N_OUT-1:0] out_vec [LANES]')
    L.append(');')
    L.append('  wire [%d:0] ff_vec [LANES];' % (max(len(flops), 1) - 1))
    L.append('  for (genvar i = 0; i < LANES; i++) begin : lane')
    conns = []
    if prog.clock:
        conns.append(f'.{prog.clock}(clk)')
    pos = 0
    for name, fields in prog.inputs:
        w = len(fields)
        sl = f'[{pos}]' if w == 1 else f'[{pos + w - 1}:{pos}]'
        conns.append(f'.{name}(in_vec[i]{sl})')
        pos += w
    pos = 0
    for name, fields in prog.outputs:
        w = len(fields)
        sl = f'[{pos}]' if w == 1 else f'[{pos + w - 1}:{pos}]'
        conns.append(f'.{name}(out_vec[i]{sl})')
        pos += w
    L.append(f'    {prog.top} u_dut (')
    L.append(',\n'.join(f'      {c}' for c in conns))
    L.append('    );')
    for k, f in enumerate(flops):
        if f['ref'] is not None:
            L.append('    if (i == 0 && $bits(u_dut.%s) != 1) begin : g_not_one_bit_%d' % (f['ref'], k))
            L.append('      $fatal(1, "ref_lanes: flip-flop %d, u_dut.%s, is not one bit in the RTL");'
                     % (k, f['ref']))
            L.append('    end')
    for k, f in enumerate(flops):
        if f['ref'] is not None:
            L.append('    assign ff_vec[i][%d] = u_dut.%s;' % (k, f['ref']))
        else:
            L.append("    assign ff_vec[i][%d] = 1'b0;   // not compared: %s" % (k, f['name']))
    if not flops:
        L.append("    assign ff_vec[i] = 1'b0;")
    L.append('  end')
    L.append('endmodule')
    with open(path, 'w') as f:
        f.write('\n'.join(L) + '\n')

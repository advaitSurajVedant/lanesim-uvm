"""Step 1 of the compiler: turn Verilog into a netlist of 4-input LUTs and flip-flops.

Yosys does the heavy lifting. After this step the design is just:
  - LUTs: up to 4 input nets, 1 output net, a truth table
  - flip-flops: D net, Q net, initial value, all clocked by one rising clock
  - ports: which nets are inputs and outputs
A net is a Yosys bit id (an int) or a constant '0' / '1'.
"""
import json
import os
import shutil
import subprocess
from dataclasses import dataclass, field

YOSYS_SCRIPT = """\
read_verilog -sv {srcs}
hierarchy -check -top {top}
# Generic synthesis, everything flattened into one module.
synth -flatten -top {top}
# A cycle-based simulator samples everything at the clock edge, so async resets become sync.
async2sync
# Turn flip-flop enables and sync resets into logic, leaving only plain D flip-flops.
dffunmap
# Map all logic into 4-input LUTs: one LUT = one tile instruction.
abc -lut 4
opt_clean -purge
tee -q -o {stat} stat
write_json {json}
"""


class CompileError(Exception):
    pass


@dataclass
class Lut:
    tt: int          # truth table: bit i is the output for input index i
    ins: list        # input nets, ins[0] is the lowest index bit
    out: object      # output net


@dataclass
class Flop:
    d: object
    q: object
    init: int        # value the flip-flop holds before the first clock edge


@dataclass
class Port:
    name: str
    bits: list       # nets, LSB first


@dataclass
class Netlist:
    top: str
    inputs: list = field(default_factory=list)     # Ports, clock excluded
    outputs: list = field(default_factory=list)    # Ports
    clock: str = ''
    luts: list = field(default_factory=list)
    flops: list = field(default_factory=list)
    names: dict = field(default_factory=dict)      # net -> readable name
    rtl_names: dict = field(default_factory=dict)  # net -> its public name with the RTL's index


def find_yosys():
    for exe in ('yosys', 'yowasp-yosys'):
        path = shutil.which(exe)
        if path:
            return path
    raise CompileError('yosys not found: install OSS CAD Suite (tools/setup_tools.sh) or '
                       '`pip install yowasp-yosys`')


def synthesize(srcs, top, out_dir):
    """Run Yosys; returns the path of the JSON netlist."""
    os.makedirs(out_dir, exist_ok=True)
    json_path = os.path.join(out_dir, 'netlist.json')
    script_path = os.path.join(out_dir, 'synth.ys')
    with open(script_path, 'w') as f:
        # Relative paths: the WebAssembly build of Yosys only sees the current directory tree.
        f.write(YOSYS_SCRIPT.format(srcs=' '.join(os.path.relpath(s) for s in srcs), top=top,
                                    stat=os.path.relpath(os.path.join(out_dir, 'stat.txt')),
                                    json=os.path.relpath(json_path)))
    log_path = os.path.join(out_dir, 'yosys.log')
    with open(log_path, 'w') as log:
        result = subprocess.run([find_yosys(), '-q', '-s', script_path], stdout=log,
                                stderr=subprocess.STDOUT)
    if result.returncode != 0:
        raise CompileError(f'yosys failed, see {log_path}')
    return json_path


def _net(bit):
    """Yosys writes constants as strings; x and z become 0."""
    if isinstance(bit, str):
        return '1' if bit == '1' else '0'
    return bit


def load(json_path, top):
    with open(json_path) as f:
        mod = json.load(f)['modules'][top]
    nl = Netlist(top=top)

    # Readable names: prefer public wires (no '$') and keep bit indices. rtl_names gives the
    # same public name with the index the RTL declares: Yosys counts bits from 0 at the LSB, so
    # `reg [7:4] r` has bit 0 = r[4] (offset 4) and `reg [0:3] u` has bit 0 = u[3] (upto).
    for name, info in mod['netnames'].items():
        public = not name.startswith('$')
        bits = info['bits']
        offset, upto = info.get('offset', 0), info.get('upto', 0)
        for i, b in enumerate(bits):
            if isinstance(b, str):
                continue
            label = name if len(bits) == 1 else f'{name}[{i}]'
            if b not in nl.names or (public and nl.names[b].startswith('$')):
                nl.names[b] = label
                if public:
                    index = offset + (len(bits) - 1 - i if upto else i)
                    nl.rtl_names[b] = name if len(bits) == 1 else f'{name}[{index}]'

    # Initial values live on the Q wires as an 'init' attribute, MSB first.
    init = {}
    for name, info in mod['netnames'].items():
        value = info.get('attributes', {}).get('init')
        if value is None:
            continue
        bits = info['bits']
        value = value.rjust(len(bits), '0')[-len(bits):]
        for i, b in enumerate(bits):
            if not isinstance(b, str):
                init[b] = 1 if value[len(bits) - 1 - i] == '1' else 0

    clocks = set()
    for name, cell in mod['cells'].items():
        kind, conn = cell['type'], cell['connections']
        if kind == '$lut':
            tt = int(cell['parameters']['LUT'], 2)
            nl.luts.append(Lut(tt=tt, ins=[_net(b) for b in conn['A']], out=conn['Y'][0]))
        elif kind == '$_DFF_P_':
            q = conn['Q'][0]
            nl.flops.append(Flop(d=_net(conn['D'][0]), q=q, init=init.get(q, 0)))
            clocks.add(_net(conn['C'][0]))
        elif kind == '$scopeinfo':
            continue
        else:
            raise CompileError(f'cell {name} has type {kind}; the compiler handles only 4-input '
                               f'LUTs and rising-edge flip-flops on one clock')
    if len(clocks) > 1:
        raise CompileError(f'{len(clocks)} clocks found; the compiler handles one clock')

    for name, port in mod['ports'].items():
        bits = [_net(b) for b in port['bits']]
        if port['direction'] == 'input':
            if len(bits) == 1 and bits[0] in clocks:
                nl.clock = name
                continue
            nl.inputs.append(Port(name, bits))
        elif port['direction'] == 'output':
            nl.outputs.append(Port(name, bits))
        else:
            raise CompileError(f'port {name}: inout ports are not supported')

    used_as_data = {n for lut in nl.luts for n in lut.ins} | {f.d for f in nl.flops}
    if clocks and (clocks & used_as_data):
        raise CompileError('the clock is also used as data; the compiler cannot handle that')
    return nl

#!/usr/bin/env bash
# synth.sh: synthesize one module for an AMD 7-series FPGA with Yosys and print what it uses.
#
#   tools/synth.sh <top module> <file list> [output folder] [-- <read_slang arguments>]
#   tools/synth.sh tile src/components/tile/rtl/tile.f src/components/tile/build/synth
#   tools/synth.sh tile src/components/tile/rtl/tile.f src/components/tile/build/synth_md6 -- -G MIN_DIST=6
#
# <file list> is the component's .f file: its SystemVerilog sources, one per line, in compile order,
# relative to the list's own folder. Arguments after "--" go to read_slang (parameters). Output: <output folder>/<top>_stat.txt (the Yosys cell
# report), <top>.log, and one summary line on stdout.
#
# Yosys reads the SystemVerilog through its slang plugin (part of OSS CAD Suite) and maps it
# with synth_xilinx. These are resource counts after technology mapping, not a placed-and-routed
# result: there is no timing here.
#
# SYNTH_PREP, if set, is a list of Yosys commands run right after reading the sources, for example
# to drop the parameters of a black box. No component's Makefile uses it today.
set -euo pipefail
[ $# -ge 2 ] || { sed -n '2,6p' "$0"; exit 2; }
top="$1"; flist="$2"; shift 2
out="build/synth"
if [ $# -gt 0 ] && [ "$1" != "--" ]; then out="$1"; shift; fi
[ "${1:-}" != "--" ] || shift
params=("$@")
TOOLS="${TOOLS:-$HOME/tools}"
[ -x "$TOOLS/oss-cad-suite/bin/yosys" ] && export PATH="$TOOLS/oss-cad-suite/bin:$PATH"
dir="$(cd "$(dirname "$flist")" && pwd)"
files="$(sed "s:^:$dir/:" "$flist" | tr '\n' ' ')"
mkdir -p "$out"

# Yosys keeps a wire marked keep but still merges identical flip-flops behind it, so the
# flip-flops that drive a kept wire get keep too. (Vivado reads the RTL's dont_touch /
# equivalent_register_removal attributes and needs no such step.)
yosys -q -m slang -p "read_slang $files --top $top ${params[*]:-}; ${SYNTH_PREP:-} hierarchy -top $top; proc; \
  setattr -set keep 1 w:* a:keep %i %ci1 t:\$dff t:\$adff %u %i; \
  synth_xilinx -family xc7 -flatten -top $top; tee -q -o $out/${top}_stat.txt stat" \
  > "$out/$top.log" 2>&1 || { echo "$top: yosys failed, see $out/$top.log"; exit 1; }

count() {   # count <cell regex>: sum of matching cell counts in the report
  awk -v re="$1" '$2 ~ re && $1 ~ /^[0-9]+$/ { n += $1 } END { print n + 0 }' "$out/${top}_stat.txt"
}

printf '%-12s %7s %7s %7s %9s %9s %9s\n' module LUTs FFs LUTRAM RAMB36 RAMB18 SRL
printf '%-12s %7s %7s %7s %9s %9s %9s\n' "$top" \
  "$(count '^LUT[1-6]$')" "$(count '^FD')" "$(count '^RAM(32|64|128|256)')" \
  "$(count '^RAMB36')" "$(count '^RAMB18')" "$(count '^SRL')"

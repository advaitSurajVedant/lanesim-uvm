#!/usr/bin/env bash
# Synthesize the tiles for an AMD 7-series FPGA with Yosys (synth_xilinx) and print what each uses.
#
#   scripts/synth.sh            # v0, v1, v1 with one truth-table register instead of four, v2
#
# Yosys reads the SystemVerilog through its slang plugin (part of OSS CAD Suite). These are
# resource counts after technology mapping, not a placed-and-routed result: there is no timing
# here. Output: build/synth/<name>_stat.txt and a summary table on stdout.
set -euo pipefail
cd "$(dirname "$0")/.."
TOOLS="${TOOLS:-$HOME/tools}"
[ -x "$TOOLS/oss-cad-suite/bin/yosys" ] && export PATH="$TOOLS/oss-cad-suite/bin:$PATH"
mkdir -p build/synth

run() {   # run <name> <top> <files...> [-- <read_slang options>]
  local name="$1" top="$2"; shift 2
  local files=() opts=()
  while [ $# -gt 0 ] && [ "$1" != "--" ]; do files+=("$1"); shift; done
  [ $# -gt 0 ] && { shift; opts=("$@"); }
  # Yosys keeps a wire marked keep but still merges identical flip-flops behind it, so the
  # truth-table copies (g_tt) get keep on their flip-flop cells too. Vivado reads the RTL's
  # dont_touch / equivalent_register_removal attributes and needs no such step.
  yosys -q -m slang -p "read_slang ${files[*]} --top $top ${opts[*]}; hierarchy -top $top; proc; \
    setattr -set keep 1 w:*g_tt* %ci1 t:\$dff t:\$adff %u %i; \
    synth_xilinx -family xc7 -top $top; tee -q -o build/synth/${name}_stat.txt stat" \
    > "build/synth/$name.log" 2>&1 || { echo "$name: yosys failed, see build/synth/$name.log"; return 1; }
}

run v0     lanesim_tile_v0 rtl/lanesim_pkg.sv uvm/ref/lanesim_tile_v0.sv &
run v1     lanesim_tile_v1 rtl/lanesim_pkg.sv rtl/lanesim_sdp_ram.sv uvm/ref/lanesim_tile_v1.sv &
run v1_tt1 lanesim_tile_v1 rtl/lanesim_pkg.sv rtl/lanesim_sdp_ram.sv uvm/ref/lanesim_tile_v1.sv -- -G TT_COPIES=1 &
run v2     lanesim_tile_v2 rtl/lanesim_pkg.sv rtl/lanesim_sdp_ram.sv rtl/tile.sv &
wait

count() {   # count <stat file> <cell regex>: sum of matching cell counts
  awk -v re="$2" '$2 ~ re && $1 ~ /^[0-9]+$/ { n += $1 } END { print n + 0 }' "$1"
}

printf '%-8s %7s %7s %7s %9s %9s %9s\n' tile LUTs FFs LUTRAM RAMB36 RAMB18 SRL
for name in v0 v1 v1_tt1 v2; do
  f="build/synth/${name}_stat.txt"
  printf '%-8s %7s %7s %7s %9s %9s %9s\n' "$name" \
    "$(count "$f" '^LUT[1-6]$')" "$(count "$f" '^FD')" "$(count "$f" '^RAM(32|64|128|256)')" \
    "$(count "$f" '^RAMB36')" "$(count "$f" '^RAMB18')" "$(count "$f" '^SRL')"
done

#!/usr/bin/env bash
# fmax.sh: place and route one module for a Lattice ECP5-85 FPGA and print its clock speed.
#
#   tools/fmax.sh <top module> <file list> [output folder] [-- <read_slang arguments>]
#   tools/fmax.sh tile src/components/tile/rtl/tile.f src/components/tile/build/fmax
#   tools/fmax.sh system_cluster src/rtl/system_cluster.f build/fmax_cluster -- -G TILES=2
#
# "Place and route" is the step that puts the logic on the FPGA and wires it up. The clock speed
# is the tool's estimate after that step, not a measurement on a board.
# <file list> is the component's .f file, as for synth.sh. Arguments after "--" go to read_slang.
# SEEDS (default "1 2") is the list of nextpnr seeds. Each seed gives a slightly different result.
#
# Yosys (slang plugin, synth_ecp5) writes <output folder>/<top>.json and <top>_stat.txt. nextpnr-ecp5
# runs once per seed for an ECP5-85, speed grade 8, and writes pnr_s<seed>.log and report_s<seed>.json.
# It runs with --out-of-context: no I/O pads, so a path that starts or ends at a port is not timed.
# Only paths between registers and RAMs inside the module are counted. The target is 100 MHz.
#
# Output: one line per clock and seed (the last "Max frequency" line of the log, which is the
# one after routing), the slowest path of the first seed, and the cell counts.
set -euo pipefail
[ $# -ge 2 ] || { sed -n '2,6p' "$0"; exit 2; }
top="$1"; flist="$2"; shift 2
out="build/fmax"
if [ $# -gt 0 ] && [ "$1" != "--" ]; then out="$1"; shift; fi
[ "${1:-}" != "--" ] || shift
params=("$@")
seeds="${SEEDS:-1 2}"
TOOLS="${TOOLS:-$HOME/tools}"
[ -x "$TOOLS/oss-cad-suite/bin/yosys" ] && export PATH="$TOOLS/oss-cad-suite/bin:$PATH"
dir="$(cd "$(dirname "$flist")" && pwd)"
files="$(sed "s:^:$dir/:" "$flist" | tr '\n' ' ')"
mkdir -p "$out"

fail() {   # fail <message> <log>
  echo "$top: $1, last lines of $2:"; tail -n 15 "$2"; exit 1
}

yosys -q -m slang -p "read_slang $files --top $top ${params[*]:-}; \
  synth_ecp5 -top $top -json $out/$top.json; tee -q -o $out/${top}_stat.txt stat" \
  > "$out/$top.log" 2>&1 || fail "yosys failed" "$out/$top.log"

for s in $seeds; do
  nextpnr-ecp5 --85k --package CABGA756 --speed 8 --out-of-context --json "$out/$top.json" \
    --freq 100 --lpf-allow-unconstrained --timing-allow-fail --seed "$s" \
    --report "$out/report_s$s.json" > "$out/pnr_s$s.log" 2>&1 || fail "nextpnr failed (seed $s)" "$out/pnr_s$s.log"
  # The last "Max frequency" line per clock is the one after routing.
  awk -v s="$s" -F"'" '/Max frequency for clock/ { split($3, a, " "); f[$2] = a[2] }
    END { for (c in f) printf "seed %s  %-12s %7.2f MHz\n", s, c, f[c] }' "$out/pnr_s$s.log" | sort
done

# Slowest clock of the first seed, and its critical path.
first="${seeds%% *}"; log="$out/pnr_s$first.log"
awk -F"'" '/Max frequency for clock/ { split($3, a, " "); f[$2] = a[2] }
  END { m = ""; for (c in f) if (m == "" || f[c] < f[m]) m = c; print m }' "$log" > "$out/.slowest"
clk="$(cat "$out/.slowest")"; rm -f "$out/.slowest"
[ -n "$clk" ] || fail "no clock found" "$log"
# A log can hold a report per stage; the last one for the clock is the post-route one.
awk -v clk="$clk" -v first="$first" '
  /Critical path report for clock/ {
    on = index($0, "clock \047" clk "\047") > 0
    if (on) { src = ""; snk = ""; tot = "" }
    next }
  /Critical path report|Max frequency/ { on = 0 }
  on && / Source / { if (src == "") src = $0; tot = $4 }
  on && / Sink /   { snk = $0 }
  END { sub(/^.* Source /, "", src); sub(/^.* Sink /, "", snk)
        printf "slowest path, clock %s, seed %s, %s ns:\n  from %s\n  to   %s\n", clk, first, tot, src, snk }' "$log"

count() {   # count <cell name>: its count in the Yosys report
  awk -v c="$1" '$2 == c && $1 ~ /^[0-9]+$/ { n += $1 } END { print n + 0 }' "$out/${top}_stat.txt"
}
echo "cells: LUT4 $(count LUT4)  FF $(count TRELLIS_FF)  block RAM (DP16KD) $(count DP16KD)  LUT RAM (TRELLIS_DPR16X4) $(count TRELLIS_DPR16X4)"

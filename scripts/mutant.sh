#!/usr/bin/env bash
# Build the lockstep bench with some of the tile's forwarding paths switched off, run it, and
# check that it notices. Called by `make mutant-lockstep` (v1) and `make mutant-lockstep-v2`.
#
#   scripts/mutant.sh <tile> <mask> <programs> "<verilator command>" <sources...>
#
# v1: mask is 3 bits, one per bypass path: bit 0 forwards results 1 slot old, bit 1 2, bit 2 3.
# v2: mask is 5 bits, bit d-1 forwards results d slots old (d = 1..5).
# A 0 switches that path off: 110 is v1 without its 1-slot path; 000 is v1 with none.
set -u
tile="$1"; mask="$2"; progs="$3"; vl="$4"; shift 4
if [ "$tile" = v2 ]; then
  defs="+define+LOCK_V2 +define+V2_FWD=5'b$mask"; label="v2 forwarding mask"
else
  defs="+define+V1_BYPASS=3'b$mask"; label="bypass mask"
fi
dir="build/lockstep_${tile}_fwd_$mask"
mkdir -p "$dir"
if ! $vl $defs --top-module v1_lockstep_tb -Mdir "$dir" "$@" > "$dir/build.log" 2>&1; then
  grep -m 20 -A3 '%Error' "$dir/build.log"
  exit 1
fi
"$dir/Vv1_lockstep_tb" "+PROGS=$progs" +verilator+error+limit+100000 > "$dir/run.log" 2>&1
mismatches=$(grep -c '^MISMATCH' "$dir/run.log")
sva=$(grep -c 'TILE_SVA' "$dir/run.log")
if grep -q "LOCKSTEP FAILED" "$dir/run.log" || [ "$sva" -gt 0 ]; then
  echo "$label $mask: CAUGHT ($mismatches mismatches shown, $sva assertion failures)"
else
  echo "$label $mask: NOT CAUGHT, see $dir/run.log"
  exit 1
fi

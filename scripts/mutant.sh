#!/usr/bin/env bash
# Build the lockstep bench with some of v2's bypass paths switched off, run it, and check that it
# notices. Called by `make mutant-lockstep` once per mask.
#
#   scripts/mutant.sh <mask> <programs> "<verilator command>" <sources...>
#
# mask is 3 bits, one per bypass path: bit 0 forwards results 1 slot old, bit 1 2 slots, bit 2 3.
# 110 switches off the 1-slot path only; 000 switches off all of them.
set -u
mask="$1"; progs="$2"; vl="$3"; shift 3
dir="build/lockstep_bypass_$mask"
mkdir -p "$dir"
if ! $vl "+define+V2_BYPASS=3'b$mask" --top-module v2_lockstep_tb -Mdir "$dir" "$@" \
     > "$dir/build.log" 2>&1; then
  grep -m 20 -A3 '%Error' "$dir/build.log"
  exit 1
fi
"$dir/Vv2_lockstep_tb" "+PROGS=$progs" +verilator+error+limit+100000 > "$dir/run.log" 2>&1
mismatches=$(grep -c '^MISMATCH' "$dir/run.log")
sva=$(grep -c 'TILE_SVA' "$dir/run.log")
if grep -q "LOCKSTEP FAILED" "$dir/run.log" || [ "$sva" -gt 0 ]; then
  echo "bypass mask $mask: CAUGHT ($mismatches mismatches shown, $sva assertion failures)"
else
  echo "bypass mask $mask: NOT CAUGHT, see $dir/run.log"
  exit 1
fi

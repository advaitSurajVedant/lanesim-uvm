#!/usr/bin/env bash
# setup_tools.sh: install the tools LaneSim needs into ~/tools (or $TOOLS), without sudo.
#
#   - Yosys and Verilator: from OSS CAD Suite, unless a new enough Verilator is already on PATH.
#     UVM support in Verilator is recent; LaneSim is tested with Verilator 5.052.
#   - UVM 2017-1.0 sources, from the CHIPS Alliance mirror of the Accellera releases.
#
# You also need python3, make and a C++ compiler, which Verilator uses to build simulations.
# On Debian or Ubuntu:  sudo apt install build-essential python3 git curl
#
# The firmware and the cpu's tests also need a RISC-V C compiler, riscv64-unknown-elf-gcc (it
# builds RV32I code with -march=rv32i -mabi=ilp32). This script does not install it and does not
# fail without it. Needed by: the main directory's `make fw` (and so every machine test and `make
# check-quick`), and the cpu's `make progs` and UVM tests.
# On Debian or Ubuntu:  sudo apt install gcc-riscv64-unknown-elf
#
# Each component's Makefile looks in ~/tools automatically, so nothing needs to be added to your PATH.
set -euo pipefail

TOOLS="${TOOLS:-$HOME/tools}"
MIN_VERILATOR=5.052
mkdir -p "$TOOLS"

need() { command -v "$1" >/dev/null 2>&1; }
for tool in python3 make g++ git curl tar; do
  need "$tool" || { echo "missing $tool: sudo apt install build-essential python3 git curl"; exit 1; }
done

version_ok() {   # version_ok <have> <want>: true if have >= want
  [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n1)" = "$2" ]
}

# ---- Yosys and Verilator -------------------------------------------------------------------
OCS="$TOOLS/oss-cad-suite"
have_vl=""
if need verilator; then have_vl="$(verilator --version | awk '{print $2}')"; fi
if [ -x "$OCS/bin/verilator" ]; then
  echo "OSS CAD Suite already in $OCS"
elif [ -n "$have_vl" ] && version_ok "$have_vl" "$MIN_VERILATOR" && need yosys; then
  echo "using verilator $have_vl and yosys from PATH"
else
  case "$(uname -m)" in
    x86_64)  arch=linux-x64 ;;
    aarch64) arch=linux-arm64 ;;
    *) echo "no OSS CAD Suite build for $(uname -m); install yosys and verilator >= $MIN_VERILATOR yourself"; exit 1 ;;
  esac
  url=""
  for days_ago in 0 1 2 3 4 5 6 7 8 9 10; do          # nightly builds; find the newest one
    day="$(date -d "-$days_ago day" +%Y-%m-%d)"
    candidate="https://github.com/YosysHQ/oss-cad-suite-build/releases/download/$day/oss-cad-suite-$arch-${day//-/}.tgz"
    if curl -fsIL -o /dev/null "$candidate"; then url="$candidate"; break; fi
  done
  [ -n "$url" ] || { echo "could not find a recent OSS CAD Suite build"; exit 1; }
  echo "downloading $url (about 600 MB)"
  curl -fL --progress-bar "$url" -o "$TOOLS/oss-cad-suite.tgz"
  echo "unpacking into $TOOLS"
  tar -xzf "$TOOLS/oss-cad-suite.tgz" -C "$TOOLS"
  rm "$TOOLS/oss-cad-suite.tgz"
fi

# ---- UVM -------------------------------------------------------------------------------------
UVM="$TOOLS/uvm-2017-1.0"
if [ -f "$UVM/src/uvm_pkg.sv" ]; then
  echo "UVM already in $UVM"
else
  echo "fetching UVM 2017-1.0 into $UVM"
  git clone -q --depth 1 --branch uvm-2017-1.0 https://github.com/chipsalliance/uvm-verilator "$UVM"
fi

# ---- Report ------------------------------------------------------------------------------------
[ -x "$OCS/bin/verilator" ] && export PATH="$OCS/bin:$PATH"
echo
echo "verilator: $(verilator --version)"
echo "yosys:     $(yosys -V)"
echo "python:    $(python3 --version)"
echo "UVM:       $UVM/src"
if need riscv64-unknown-elf-gcc; then
  echo "riscv:     $(riscv64-unknown-elf-gcc --version | head -n1)"
else
  echo "riscv:     riscv64-unknown-elf-gcc not found; the firmware (make fw, check-quick) and the cpu's tests need it:"
  echo "           sudo apt install gcc-riscv64-unknown-elf"
fi
echo "Ready. Try: make compile && make isa-regress"

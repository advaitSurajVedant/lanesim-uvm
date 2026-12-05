# The cpu's build. Run `make help` for the targets.

SEED      ?= 1
# Parallel C++ jobs for Verilator builds. The UVM build has a few files that each need about
# 2 GB of RAM to compile, so this stays at 4 or fewer.
JOBS      ?= $(shell n=$$(nproc 2>/dev/null || echo 4); [ $$n -gt 4 ] && n=4; echo $$n)
TOOLS     ?= $(HOME)/tools
UVM_HOME  ?= $(TOOLS)/uvm-2017-1.0/src
VERILATOR ?= verilator
PYTHON    ?= python3

# Use tools installed by ../tools/setup_tools.sh if they are there.
ifneq ($(wildcard $(TOOLS)/oss-cad-suite/bin/verilator),)
  export PATH := $(TOOLS)/oss-cad-suite/bin:$(PATH)
endif

# The cpu's RTL, in compile order: the vendored core first, then the part's own files.
# rtl/cpu.f is the one list; the tools read it too.
RTL := $(addprefix rtl/,$(shell cat rtl/cpu.f))
# Lint configuration: the vendored core's warnings are off for that file only.
VLT := rtl/cpu_vendor.vlt

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-11s %s\n", $$1, $$2}'

# ---- Static checks: no simulation --------------------------------------------------------------
.PHONY: lint
lint: ## Verilator lint of the RTL (-Wall for the part's own files)
	@$(VERILATOR) --lint-only -Wall --top-module cpu $(VLT) $(RTL) && echo "lint: clean"

# ---- Synthesis ---------------------------------------------------------------------------------
# FMAX_ARGS: read_slang arguments, for example "-G BARREL_SHIFTER=0" to measure a core option.
FMAX_ARGS ?=

.PHONY: synth fmax
synth: ## synthesize the cpu with Yosys (synth_xilinx) and print what it uses
	@../tools/synth.sh cpu rtl/cpu.f build/synth

fmax: ## place and route the cpu for a Lattice ECP5-85 (nextpnr) and print its clock speed
	@../tools/fmax.sh cpu rtl/cpu.f build/fmax $(if $(FMAX_ARGS),-- $(FMAX_ARGS))

.PHONY: clean
clean: ## delete build/
	rm -rf build

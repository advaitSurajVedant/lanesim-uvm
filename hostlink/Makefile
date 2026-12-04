# The hostlink's build. Run `make help` for the targets.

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

# The hostlink's RTL, in compile order. rtl/hostlink.f is the one list; the tools read it too.
RTL := $(addprefix rtl/,$(shell cat rtl/hostlink.f))

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-11s %s\n", $$1, $$2}'

# ---- Static checks: no simulation --------------------------------------------------------------
.PHONY: lint
lint: ## Verilator lint of the RTL
	@$(VERILATOR) --lint-only -Wall --top-module hostlink $(RTL) && echo "lint: clean"

# ---- Synthesis: resource counts for an AMD 7-series FPGA ---------------------------------------
.PHONY: synth depth
synth: ## synthesize the hostlink with Yosys (synth_xilinx) and print what it uses
	@../tools/synth.sh hostlink rtl/hostlink.f build/synth

depth: ## gates on the longest path into every register of the hostlink (unit delay, not timing)
	@$(PYTHON) ../tools/depth.py --top hostlink --flist rtl/hostlink.f --out build/depth

.PHONY: clean
clean: ## delete build/
	rm -rf build

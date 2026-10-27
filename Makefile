# LaneSim build. Run `make help` for the targets.
#
# Every target works on one design, DESIGN (default acc). A design is a folder under designs/
# with a design.mk that names its top module, its Verilog files and its UVM tests package.

DESIGN    ?= acc
TEST      ?= acc_mixed_test
SEED      ?= 1
# Parallel C++ jobs for Verilator builds. The UVM build has a few files that each need about
# 2 GB of RAM to compile, so this stays at 4 or fewer.
JOBS      ?= $(shell n=$$(nproc 2>/dev/null || echo 4); [ $$n -gt 4 ] && n=4; echo $$n)
TOOLS     ?= $(HOME)/tools
UVM_HOME  ?= $(TOOLS)/uvm-2017-1.0/src
VERILATOR ?= verilator
PYTHON    ?= python3

# Use tools installed by scripts/setup_tools.sh if they are there.
ifneq ($(wildcard $(TOOLS)/oss-cad-suite/bin/verilator),)
  export PATH := $(TOOLS)/oss-cad-suite/bin:$(PATH)
endif

include designs/$(DESIGN)/design.mk
BUILD := build/$(DESIGN)
RTL   := rtl/lanesim_pkg.sv rtl/lanesim_tile_v0.sv

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-11s %s\n", $$1, $$2}'

# ---- Compile a design into a tile program ------------------------------------------------------
COMPILER := $(wildcard compiler/*.py compiler/lanesim/*.py)

.PHONY: compile
compile: $(BUILD)/prog.hex ## compile the design (DESIGN=acc) into build/DESIGN/ and self-check it

$(BUILD)/prog.hex: $(SRCS) $(COMPILER)
	$(PYTHON) compiler/lsc.py --top $(TOP) --out $(BUILD) $(SRCS)

.PHONY: clean
clean: ## delete build/
	rm -rf build

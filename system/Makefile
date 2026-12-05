# The system's build: the hostlink and the cluster wired together. Run `make help` for the targets.

# Parallel C++ jobs for Verilator builds. The UVM build has a few files that each need about
# 2 GB of RAM to compile, so this stays at 4 or fewer.
JOBS      ?= $(shell n=$$(nproc 2>/dev/null || echo 4); [ $$n -gt 4 ] && n=4; echo $$n)
TOOLS     ?= $(HOME)/tools
VERILATOR ?= verilator
PYTHON    ?= python3

# Use tools installed by ../tools/setup_tools.sh if they are there.
ifneq ($(wildcard $(TOOLS)/oss-cad-suite/bin/verilator),)
  export PATH := $(TOOLS)/oss-cad-suite/bin:$(PATH)
endif

# The system's RTL, hostlink and cluster (tiles included), in compile order. rtl/system.f is the
# one list; the tools read it too.
RTL := $(addprefix rtl/,$(shell cat rtl/system.f))

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-10s %s\n", $$1, $$2}'

# ---- The design: acc_checked split over SPLIT tiles, as cluster/Makefile splits it ------------
SPLIT         ?= 2
SPLITS        := 2 3
SPLIT_INSTR_2 := 20
SPLIT_INSTR_3 := 16
ACC_DIR       := ../tile/uvm/designs/acc
ACC_SRCS      := $(ACC_DIR)/acc.v $(ACC_DIR)/acc_checked.v
COMPILER      := $(wildcard ../compiler/*.py ../compiler/lanesim/*.py)
DBUILD        := build/acc$(SPLIT)

.PHONY: split
split: $(DBUILD)/xchg.hex ## split the accumulator over SPLIT tiles (2 or 3) into build/accSPLIT/

$(DBUILD)/xchg.hex: $(ACC_SRCS) $(COMPILER)
	$(PYTHON) ../compiler/lsc.py --top acc_checked --out $(DBUILD) --tiles $(SPLIT) \
	  --tile-instr $(SPLIT_INSTR_$(SPLIT)) $(ACC_SRCS)

# ---- Static checks and place and route -----------------------------------------------------------
.PHONY: lint fmax
lint: ## Verilator lint of the RTL with 1, 2, 3 and 16 tiles, and with each planted bug
	@for t in 1 2 3 16; do \
	  $(VERILATOR) --lint-only -Wall -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -GTILES=$$t \
	    --top-module system $(RTL) || exit 1; \
	done
	@for b in 001 010 100; do \
	  $(VERILATOR) --lint-only -Wall -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM "-GBUGS=3'b$$b" \
	    --top-module system $(RTL) || exit 1; \
	done && echo "lint: clean"

fmax: ## place and route the system with 2 tiles for a Lattice ECP5-85 (nextpnr): both clocks
	@../tools/fmax.sh system rtl/system.f build/fmax -- -G TILES=2

.PHONY: clean
clean: ## delete build/
	rm -rf build

# The cluster's build. Run `make help` for the targets.

TOOLS     ?= $(HOME)/tools
VERILATOR ?= verilator
PYTHON    ?= python3

# Use tools installed by ../tools/setup_tools.sh if they are there.
ifneq ($(wildcard $(TOOLS)/oss-cad-suite/bin/verilator),)
  export PATH := $(TOOLS)/oss-cad-suite/bin:$(PATH)
endif

# The cluster's RTL, tiles included, in compile order. rtl/cluster.f is the one list.
RTL := $(addprefix rtl/,$(shell cat rtl/cluster.f))

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-14s %s\n", $$1, $$2}'

# ---- Synthesis: resource counts for an AMD 7-series FPGA ---------------------------------------
# The cluster without its tiles: syn/cluster_syn.f swaps the tile for a black box with its ports
# (syn/cluster_tile_stub.sv). TILES = 2, the default. The tile's own numbers are in tile/README.md.
.PHONY: synth depth
synth: ## synthesize the cluster without its tiles (Yosys synth_xilinx) and print what it uses
	@SYNTH_PREP="setparam -unset LANES -unset PROG_DEPTH -unset FWD -unset TT_COPIES t:tile;" \
	  ../tools/synth.sh cluster syn/cluster_syn.f build/synth

depth: ## gates on the longest path into every register of the cluster, 2 tiles included
	@$(PYTHON) ../tools/depth.py --top cluster --flist rtl/cluster.f \
	  --swap ../../tile/rtl/tile_sdp_ram.sv=../tile/syn/tile_sdp_ram_stub.sv --out build/depth

# ---- Static checks: no simulation --------------------------------------------------------------
.PHONY: lint
lint: ## Verilator lint of the RTL, with 1, 2, 3 and 16 tiles
	@for t in 1 2 3 16; do \
	  $(VERILATOR) --lint-only -Wall -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -GTILES=$$t \
	    --top-module cluster $(RTL) || exit 1; \
	done && echo "lint: clean"

.PHONY: clean
clean: ## delete build/
	rm -rf build

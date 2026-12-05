# The cluster's build: the cluster alone, without tiles. Run `make help` for the targets.
#
# Tests with real tiles are at the top level (../Makefile, ../uvm/README.md).

TOOLS     ?= $(HOME)/tools
VERILATOR ?= verilator

# Use tools installed by ../tools/setup_tools.sh if they are there.
ifneq ($(wildcard $(TOOLS)/oss-cad-suite/bin/verilator),)
  export PATH := $(TOOLS)/oss-cad-suite/bin:$(PATH)
endif

# The cluster's RTL in compile order. rtl/cluster.f is the one list.
RTL := $(addprefix rtl/,$(shell cat rtl/cluster.f))

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-14s %s\n", $$1, $$2}'

# ---- Static checks: no simulation --------------------------------------------------------------
.PHONY: lint
lint: ## Verilator lint of the cluster alone, with 1, 2, 3 and 16 tiles
	@for t in 1 2 3 16; do \
	  $(VERILATOR) --lint-only -Wall -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -GTILES=$$t \
	    --top-module cluster $(RTL) || exit 1; \
	done && echo "lint: clean"

.PHONY: clean
clean: ## delete build/
	rm -rf build

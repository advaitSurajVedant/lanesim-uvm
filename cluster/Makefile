# The cluster's build. Run `make help` for the targets.
#
# Row-level targets build the cluster with TILES tiles (default 3) under the row-level UVM
# environment (uvm/rows/). Design-level targets split the tile's accumulator design over SPLIT
# tiles (2 or 3, default 3) and run it under the design-level UVM environment (uvm/design/).

SEED      ?= 1
TILES     ?= 3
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

# The cluster's RTL, tiles included, in compile order. rtl/cluster.f is the one list.
RTL := $(addprefix rtl/,$(shell cat rtl/cluster.f))

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-14s %s\n", $$1, $$2}'

VLT_QUIET := -Wno-fatal -Wno-lint -Wno-style
UVM_FLAGS := --binary -j $(JOBS) --assert --timing $(VLT_QUIET) -Wno-SYMRSVDWORD -Wno-ZERODLY \
  -Wno-CONSTRAINTIGN +define+UVM_NO_DPI +define+LANESIM_UVM +incdir+$(UVM_HOME)

define need_uvm
	@test -f $(UVM_HOME)/uvm_pkg.sv || \
	  (echo "UVM sources not found at $(UVM_HOME); run tools/setup_tools.sh or set UVM_HOME"; false)
endef

# ---- Row-level UVM: random programs and exchange tables against a model ------------------------
ROWS_DIR   := build/rows$(TILES)
ROWS_BIN   := $(ROWS_DIR)/uvm/Vtb_rows_top
ROWS_SRCS  := $(RTL) ../tile/uvm/sva/tile_sva.sv uvm/sva/cluster_sva.sv uvm/cluster_if.sv \
              ../tile/uvm/isa/isa_gen_pkg.sv uvm/rows/rows_uvm_pkg.sv uvm/rows/rows_tests_pkg.sv \
              uvm/rows/tb_rows_top.sv
ROWS_DEPS  := $(ROWS_SRCS) $(shell find uvm/rows -name "*.sv") ../tile/uvm/isa/env/isa_model.sv
ROWS_TESTS := rows_smoke_test rows_random_test rows_host_test rows_length_test rows_xchg_test \
              rows_stall_test rows_error_test rows_missing_test rows_closure_test
TEST       ?= rows_smoke_test

define rows_build   # $(1) = output directory, $(2) = extra defines
	$(need_uvm)
	@mkdir -p $(1)
	@echo "verilator: building the row-level UVM testbench, log in $(1)/build.log"
	@$(VERILATOR) $(UVM_FLAGS) +define+CLUSTER_TILES=$(TILES) $(2) --top-module tb_rows_top \
	  -Mdir $(1) $(UVM_HOME)/uvm_pkg.sv $(ROWS_SRCS) > $(1)/build.log 2>&1 \
	  || (grep -m 20 -A3 '%Error' $(1)/build.log; false)
endef

.PHONY: rows-build sim rows-regress regress
rows-build: $(ROWS_BIN) ## build the row-level UVM testbench

$(ROWS_BIN): $(ROWS_DEPS)
	$(call rows_build,$(ROWS_DIR)/uvm,)

sim: $(ROWS_BIN) ## run one row-level test: make sim TEST=rows_stall_test SEED=3
	@$(PYTHON) ../tools/regress.py --bin $(ROWS_BIN) --logs $(ROWS_DIR)/logs --seed $(SEED) $(TEST)

rows-regress: $(ROWS_BIN) ## run every row-level test
	@$(PYTHON) ../tools/regress.py --bin $(ROWS_BIN) --logs $(ROWS_DIR)/logs --seed $(SEED) $(ROWS_TESTS)

# ---- Design-level UVM: the accumulator split over SPLIT tiles, 64 lanes against its RTL ---------
# acc2: 2 tiles of 20 instructions. acc3: 3 tiles of 16 instructions. The design needs 38
# instructions on one tile, so both splits put real work on every tile and use the exchange.
SPLIT        ?= 3
SPLITS       := 2 3
SPLIT_INSTR_2 := 20
SPLIT_INSTR_3 := 16
ACC_DIR      := ../tile/uvm/designs/acc
ACC_SRCS     := $(ACC_DIR)/acc.v $(ACC_DIR)/acc_checked.v
DBUILD       := build/acc$(SPLIT)
DESIGN_BIN   := $(DBUILD)/uvm/Vtb_design_top
DESIGN_TESTS := acc_smoke_test acc_random_test acc_mixed_test acc_corner_test acc_reset_test
DESIGN_TEST  ?= acc_mixed_test
COMPILER     := $(wildcard ../compiler/*.py ../compiler/lanesim/*.py)
DESIGN_SRCS  := $(RTL) $(ACC_SRCS) $(DBUILD)/ref_lanes.sv ../tile/uvm/tile_if.sv \
                ../tile/uvm/design/ref_lanes_if.sv ../tile/uvm/sva/tile_sva.sv \
                ../tile/uvm/sva/acc_sva.sv uvm/sva/cluster_sva.sv uvm/cluster_if.sv \
                uvm/design/design_uvm_pkg.sv uvm/design/design_acc_tests_pkg.sv \
                uvm/design/tb_design_top.sv

.PHONY: split design-build design-sim design-regress perf fault-demo
split: $(DBUILD)/xchg.hex ## split the accumulator over SPLIT tiles (2 or 3) into build/accSPLIT/

$(DBUILD)/xchg.hex: $(ACC_SRCS) $(COMPILER)
	$(PYTHON) ../compiler/lsc.py --top acc_checked --out $(DBUILD) --tiles $(SPLIT) \
	  --tile-instr $(SPLIT_INSTR_$(SPLIT)) $(ACC_SRCS)

design-build: $(DESIGN_BIN) ## build the design-level UVM testbench for SPLIT

$(DESIGN_BIN): $(DBUILD)/xchg.hex $(DESIGN_SRCS) $(shell find uvm/design ../tile/uvm/design -name "*.sv")
	$(need_uvm)
	@mkdir -p $(DBUILD)/uvm
	@echo "verilator: building the design-level UVM testbench for acc$(SPLIT), log in $(DBUILD)/uvm/build.log"
	@$(VERILATOR) $(UVM_FLAGS) --top-module tb_design_top -Mdir $(DBUILD)/uvm $(UVM_HOME)/uvm_pkg.sv \
	  $(firstword $(RTL)) $(DBUILD)/cluster_map_pkg.sv $(filter-out $(firstword $(RTL)),$(DESIGN_SRCS)) \
	  > $(DBUILD)/uvm/build.log 2>&1 || (grep -m 20 -A3 '%Error' $(DBUILD)/uvm/build.log; false)

design-sim: $(DESIGN_BIN) ## run one design-level test: make design-sim SPLIT=2 DESIGN_TEST=acc_random_test
	@$(PYTHON) ../tools/regress.py --bin $(DESIGN_BIN) --prog $(DBUILD) --logs $(DBUILD)/logs \
	  --seed $(SEED) $(DESIGN_TEST)

design-regress: ## run every design-level test on both splits (acc2, acc3)
	@for s in $(SPLITS); do \
	  echo "acc split over $$s tiles:"; \
	  $(MAKE) --no-print-directory design-one SPLIT=$$s || exit 1; \
	done

.PHONY: design-one
design-one: $(DESIGN_BIN)
	@$(PYTHON) ../tools/regress.py --bin $(DESIGN_BIN) --prog $(DBUILD) --logs $(DBUILD)/logs \
	  --seed $(SEED) $(DESIGN_TESTS)

regress: ## the row-level tests (TILES tiles), then the design-level tests on both splits
	@$(MAKE) --no-print-directory rows-regress
	@$(MAKE) --no-print-directory design-regress

perf: ## clocks per simulated cycle of acc on SPLIT tiles, counted by the driver (clk/cycle column)
	@$(MAKE) --no-print-directory design-sim DESIGN_TEST=acc_random_test

fault-demo: $(DESIGN_BIN) ## change one exchange entry of the split and show the scoreboard catch it
	@$(PYTHON) uvm/flip_entry.py $(DBUILD) $(DBUILD)_fault
	@$(PYTHON) ../tools/regress.py --expect-mismatch --bin $(DESIGN_BIN) --prog $(DBUILD)_fault \
	  --logs $(DBUILD)_fault/logs --seed $(SEED) acc_mixed_test

# ---- Planted bugs in the RTL: one build each; the tests must catch every one ------------------
# Bit 0: the exchange skips its last entry. Bit 1: no stall. Bit 2: the exchange starts when the
# first tile ends. Bit 3: the table entry in the read slot is not held on a stall.
MUTANTS ?= 0001 0010 0100 1000

.PHONY: mutants mutant-one
mutants: ## each planted RTL bug in turn, then a changed exchange entry; the tests must catch all
	@for m in $(MUTANTS); do \
	  $(MAKE) --no-print-directory mutant-one MUT_BUGS=$$m || exit 1; \
	done
	@echo "changed exchange entry, acc split over $(SPLIT) tiles:"
	@$(MAKE) --no-print-directory fault-demo

MUT_DIR := build/rows$(TILES)_mut_$(MUT_BUGS)

mutant-one:
	@echo "planted bugs $(MUT_BUGS):"
	$(call rows_build,$(MUT_DIR)/uvm,"+define+CLUSTER_BUGS=4'b$(MUT_BUGS)")
	@$(PYTHON) ../tools/regress.py --expect-mismatch --bin $(MUT_DIR)/uvm/Vtb_rows_top \
	  --logs $(MUT_DIR)/logs --seed $(SEED) rows_random_test rows_stall_test rows_length_test

# ---- Synthesis: resource counts for an AMD 7-series FPGA ---------------------------------------
# The cluster without its tiles: syn/cluster_syn.f swaps the tile for a black box with its ports
# (syn/cluster_tile_stub.sv). TILES = 2, the default. The tile's own numbers are in tile/README.md.
.PHONY: synth depth fmax
synth: ## synthesize the cluster without its tiles (Yosys synth_xilinx) and print what it uses
	@SYNTH_PREP="setparam -unset LANES -unset PROG_DEPTH -unset MIN_DIST -unset TT_COPIES t:tile;" \
	  ../tools/synth.sh cluster syn/cluster_syn.f build/synth

depth: ## gates on the longest path into every register of the cluster, 2 tiles included
	@$(PYTHON) ../tools/depth.py --top cluster --flist rtl/cluster.f \
	  --swap ../../tile/rtl/tile_sdp_ram.sv=../tile/syn/tile_sdp_ram_stub.sv --out build/depth
fmax: ## place and route the cluster with 2 tiles for a Lattice ECP5-85 (nextpnr) and print its clock speed
	@../tools/fmax.sh cluster rtl/cluster.f build/fmax -- -G TILES=2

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

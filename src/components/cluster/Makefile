# The cluster's build: the cluster alone, without tiles. Run `make help` for the targets.
#
# The row-level testbench (uvm/rows/) runs the cluster with TILES tile responders (default 3) on
# its tile side. Tests of the cluster with real tiles are at the top level (../Makefile,
# ../uvm/README.md).

SEED      ?= 1
TILES     ?= 3
# AW=<n> builds every target for tiles with that row address width (tile_pkg::AW, set by the macro
# LANESIM_AW), 10 to 12, under build/aw<n>/. Without it, or with 10, AW is the default, 10, and
# every path and command is build/... as it is without AW.
AW        ?= 10
ifeq ($(AW),10)
  B       := build
  AW_VLT  :=
  AW_SYN  :=
else
  B       := build/aw$(AW)
  AW_VLT  := +define+LANESIM_AW=$(AW)
  AW_SYN  := -D LANESIM_AW=$(AW)
endif
# Parallel C++ jobs for Verilator builds. The UVM build has a few files that each need about
# 2 GB of RAM to compile, so this stays at 4 or fewer.
JOBS      ?= $(shell n=$$(nproc 2>/dev/null || echo 4); [ $$n -gt 4 ] && n=4; echo $$n)
TOOLS     ?= $(HOME)/tools
UVM_HOME  ?= $(TOOLS)/uvm-2017-1.0/src
VERILATOR ?= verilator
PYTHON    ?= python3

# Use tools installed by ../../../tools/setup_tools.sh if they are there.
ifneq ($(wildcard $(TOOLS)/oss-cad-suite/bin/verilator),)
  export PATH := $(TOOLS)/oss-cad-suite/bin:$(PATH)
endif

# The cluster's RTL in compile order. rtl/cluster.f is the one list.
RTL := $(addprefix rtl/,$(shell cat rtl/cluster.f))

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-14s %s\n", $$1, $$2}'

VLT_QUIET := -Wno-fatal -Wno-lint -Wno-style
# -Werror-USERFATAL: a build-time check that fails ($fatal in a generate) stops the build.
UVM_FLAGS := --binary -j $(JOBS) --assert --timing $(VLT_QUIET) -Wno-SYMRSVDWORD -Wno-ZERODLY \
  -Wno-CONSTRAINTIGN -Werror-USERFATAL +define+UVM_NO_DPI +define+LANESIM_UVM +incdir+$(UVM_HOME) $(AW_VLT)

define need_uvm
	@test -f $(UVM_HOME)/uvm_pkg.sv || \
	  (echo "UVM sources not found at $(UVM_HOME); run tools/setup_tools.sh or set UVM_HOME"; false)
endef

# ---- Row-level UVM: the cluster alone, random programs and exchange tables against a model ------
ROWS_DIR   := $(B)/rows$(TILES)
ROWS_BIN   := $(ROWS_DIR)/uvm/Vtb_rows_top
ROWS_SRCS  := $(RTL) uvm/sva/cluster_sva.sv uvm/cluster_if.sv uvm/cluster_tile_if.sv \
              ../tile/uvm/isa/isa_gen_pkg.sv uvm/rows/rows_uvm_pkg.sv uvm/rows/rows_tests_pkg.sv \
              uvm/rows/tb_rows_top.sv
ROWS_DEPS  := $(ROWS_SRCS) $(shell find uvm/rows -name "*.sv") ../tile/uvm/isa/env/isa_model.sv
ROWS_TESTS := rows_smoke_test rows_random_test rows_host_test rows_length_test rows_xchg_test \
              rows_stall_test rows_error_test rows_missing_test rows_count_test rows_closure_test
TEST       ?= rows_smoke_test

define rows_build   # $(1) = output directory, $(2) = extra defines, $(3) = tiles (default TILES)
	$(need_uvm)
	@mkdir -p $(1)
	@echo "verilator: building the row-level UVM testbench, log in $(1)/build.log"
	@$(VERILATOR) $(UVM_FLAGS) +define+CLUSTER_TILES=$(or $(3),$(TILES)) $(2) --top-module tb_rows_top \
	  -Mdir $(1) $(UVM_HOME)/uvm_pkg.sv $(ROWS_SRCS) > $(1)/build.log 2>&1 \
	  || (grep -m 20 -A3 '%Error' $(1)/build.log; false)
endef

.PHONY: build sim regress
build: $(ROWS_BIN) ## build the row-level UVM testbench: the cluster with TILES tile responders

$(ROWS_BIN): $(ROWS_DEPS)
	$(call rows_build,$(ROWS_DIR)/uvm,)

sim: $(ROWS_BIN) ## run one test: make sim TEST=rows_stall_test SEED=3
	@$(PYTHON) ../../../tools/regress.py --bin $(ROWS_BIN) --logs $(ROWS_DIR)/logs --seed $(SEED) $(TEST)

regress: $(ROWS_BIN) ## run the 10 row-level tests
	@$(PYTHON) ../../../tools/regress.py --bin $(ROWS_BIN) --logs $(ROWS_DIR)/logs --seed $(SEED) $(ROWS_TESTS)

# ---- Planted bugs in the RTL: one build each; the tests must catch every one ------------------
# Bit 0: the exchange skips its last entry. Bit 1: no stall. Bit 2: the exchange starts when the
# first tile ends. Bit 3: the table entry in the read slot is not held on a stall. Bit 4: a tile's
# error is taken only in the clock of its done.
# Each build (about 1 GB) is deleted after its run, caught or not; the logs stay.
MUTANTS   ?= 00001 00010 00100 01000 10000
MUT_TESTS ?= rows_random_test rows_stall_test rows_length_test
# Bit 4 needs tile errors, which random programs never raise. The run's final error is still
# right, so the scoreboard sees nothing: an assertion must fire (--expect-bug).
MUT_TESTS_10000  := rows_error_test rows_closure_test
MUT_EXPECT_10000 := --expect-bug

.PHONY: mutants mutant-one
mutants: ## each of the 5 planted bugs in turn; the tests must catch every one
	@for m in $(MUTANTS); do \
	  $(MAKE) --no-print-directory mutant-one MUT_BUGS=$$m || exit 1; \
	done

MUT_DIR := $(B)/rows$(TILES)_mut_$(MUT_BUGS)

mutant-one:
	@echo "planted bugs $(MUT_BUGS):"
	$(call rows_build,$(MUT_DIR)/uvm,"+define+CLUSTER_BUGS=5'b$(MUT_BUGS)")
	@$(PYTHON) ../../../tools/regress.py $(or $(MUT_EXPECT_$(MUT_BUGS)),--expect-mismatch) \
	  --bin $(MUT_DIR)/uvm/Vtb_rows_top --logs $(MUT_DIR)/logs --seed $(SEED) \
	  $(or $(MUT_TESTS_$(MUT_BUGS)),$(MUT_TESTS)); r=$$?; rm -rf $(MUT_DIR)/uvm; exit $$r

# ---- Code coverage of the RTL: lines and toggles --------------------------------------------------
# A separate build with Verilator's line and toggle coverage in build/cov/ (coverage slows the
# simulation, so the normal build stays without it). Every test of `make regress` runs once on SEED
# and writes one data file into build/cov/data/; tools/coverage.py merges them and prints the
# table for the files of rtl/cluster.f. A second coverage build has 16 tile responders, the most
# the cluster has, so tile numbers use all 4 bits; it runs the tests that need no tile number at or
# above TILES (COV16_TESTS: not rows_missing_test and rows_closure_test; rows_error_test leaves
# out its causes that need one; not rows_count_test, which does not depend on TILES). Every point
# must be hit or listed with its reason in uvm/coverage_exclude.txt: a point that is neither
# (build/cov/holes.txt), a stale exclusion or a failed build or test fails the target.
COV_FLAGS := --coverage-line --coverage-toggle
COV_DIR   := $(B)/cov
COV_BIN   := $(COV_DIR)/rows$(TILES)/uvm/Vtb_rows_top
COV_BIN16 := $(COV_DIR)/rows16/uvm/Vtb_rows_top
COV16_TESTS := rows_smoke_test rows_random_test rows_host_test rows_length_test rows_xchg_test \
               rows_stall_test rows_error_test
# $(1) = tests: one data file per test and seed, build/cov/data/<test>_s<seed>.dat
cov_args   = $(foreach t,$(1),--test-args $(t)=+verilator+coverage+file+$(COV_DIR)/data/$(t)_s{seed}.dat)

.PHONY: coverage
coverage: $(COV_BIN) $(COV_BIN16) ## line and toggle coverage of the RTL: every regress test, and 7 of them with 16 tiles (build/cov/)
	@rm -rf $(COV_DIR)/data && mkdir -p $(COV_DIR)/data
	@echo "row level, $(TILES) tile responders, coverage build:"
	@$(PYTHON) ../../../tools/regress.py --bin $(COV_BIN) --logs $(COV_DIR)/rows$(TILES)/logs --seed $(SEED) \
	  $(call cov_args,$(ROWS_TESTS)) $(ROWS_TESTS)
	@echo "row level, 16 tile responders, coverage build:"
	@$(PYTHON) ../../../tools/regress.py --bin $(COV_BIN16) --logs $(COV_DIR)/rows16/logs --seed $(SEED) \
	  $(foreach t,$(COV16_TESTS),--test-args $(t)=+verilator+coverage+file+$(COV_DIR)/data/$(t)_t16_s{seed}.dat) \
	  $(COV16_TESTS)
	@$(PYTHON) ../../../tools/coverage.py --flist rtl/cluster.f --out $(COV_DIR) \
	  --exclude uvm/coverage_exclude.txt --strict \
	  --title "cluster, regress ($(TILES) tile responders) and 7 tests with 16, SEED=$(SEED)" $(COV_DIR)/data/*.dat

$(COV_BIN): $(ROWS_DEPS)
	$(call rows_build,$(COV_DIR)/rows$(TILES)/uvm,$(COV_FLAGS))

$(COV_BIN16): $(ROWS_DEPS)
	$(call rows_build,$(COV_DIR)/rows16/uvm,$(COV_FLAGS),16)

# ---- Synthesis and timing: the cluster alone, TILES = 2 ----------------------------------------
.PHONY: synth depth fmax
synth: ## synthesize the cluster (Yosys synth_xilinx, TILES = 2) and print what it uses
	@../../../tools/synth.sh cluster rtl/cluster.f $(B)/synth $(if $(AW_SYN),-- $(AW_SYN))

# tools/depth.py takes no macro: depth is at AW = 10 only.
depth: ## gates on the longest path into every register of the cluster (TILES = 2)
	@$(if $(AW_VLT),echo "make depth: AW = 10 only (tools/depth.py takes no macro)"; false)
	@$(PYTHON) ../../../tools/depth.py --top cluster --flist rtl/cluster.f \
	  --swap ../../tile/rtl/tile_sdp_ram.sv=../tile/syn/tile_sdp_ram_stub.sv --out build/depth

fmax: ## place and route the cluster (TILES = 2) for a Lattice ECP5-85 (nextpnr): clock speed
	@../../../tools/fmax.sh cluster rtl/cluster.f $(B)/fmax -- -G TILES=2 $(AW_SYN)

# ---- Static checks: no simulation --------------------------------------------------------------
.PHONY: lint
lint: ## Verilator lint of the cluster alone, with 1, 2, 3 and 16 tiles
	@for t in 1 2 3 16; do \
	  $(VERILATOR) --lint-only -Wall -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -GTILES=$$t $(AW_VLT) \
	    --top-module cluster $(RTL) || exit 1; \
	done && echo "lint: clean"

.PHONY: clean
clean: ## delete build/
	rm -rf build

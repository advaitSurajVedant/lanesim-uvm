# The top level's build: rtl/system.sv (the hostlink and the cluster wired together) and the
# tests of the parts together in uvm/. Each part's own build is in its folder. Run `make help`
# for the targets.
#
# The UVM testbench runs the tile's accumulator design, split by the compiler over SPLIT tiles
# (2 or 3) as cluster/Makefile does, through the hostlink on the cluster. One build per split,
# under build/acc<SPLIT>/.

SEED      ?= 1
# Parallel C++ jobs for Verilator builds. The UVM build has a few files that each need about
# 2 GB of RAM to compile, so this stays at 4 or fewer.
JOBS      ?= $(shell n=$$(nproc 2>/dev/null || echo 4); [ $$n -gt 4 ] && n=4; echo $$n)
TOOLS     ?= $(HOME)/tools
UVM_HOME  ?= $(TOOLS)/uvm-2017-1.0/src
VERILATOR ?= verilator
PYTHON    ?= python3

# Use tools installed by tools/setup_tools.sh if they are there.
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
ACC_DIR       := tile/uvm/designs/acc
ACC_SRCS      := $(ACC_DIR)/acc.v $(ACC_DIR)/acc_checked.v
COMPILER      := $(wildcard compiler/*.py compiler/lanesim/*.py)
DBUILD        := build/acc$(SPLIT)

.PHONY: split
split: $(DBUILD)/xchg.hex ## split the accumulator over SPLIT tiles (2 or 3) into build/accSPLIT/

$(DBUILD)/xchg.hex: $(ACC_SRCS) $(COMPILER)
	$(PYTHON) compiler/lsc.py --top acc_checked --out $(DBUILD) --tiles $(SPLIT) \
	  --tile-instr $(SPLIT_INSTR_$(SPLIT)) $(ACC_SRCS)

# ---- UVM: a controller runs the design through the hostlink on the cluster ---------------------
VLT_QUIET := -Wno-fatal -Wno-lint -Wno-style
UVM_FLAGS := --binary -j $(JOBS) --assert --timing --timescale 1ns/1ps $(VLT_QUIET) -Wno-SYMRSVDWORD \
  -Wno-ZERODLY -Wno-CONSTRAINTIGN +define+UVM_NO_DPI +define+LANESIM_UVM +incdir+$(UVM_HOME) \
  +incdir+hostlink

# The lower parts' own assertions stay bound in: hostlink_sva, cluster_sva, tile_sva (and acc_sva
# in the reference copies).
TB_SRCS := $(DBUILD)/ref_lanes.sv tile/uvm/tile_if.sv tile/uvm/design/ref_lanes_if.sv \
  hostlink/uvm/hostlink_if.sv hostlink/uvm/sva/hostlink_sva.sv cluster/uvm/sva/cluster_sva.sv \
  tile/uvm/sva/tile_sva.sv tile/uvm/sva/acc_sva.sv uvm/sva/system_sva.sv \
  hostlink/uvm/hostlink/hostlink_uvm_pkg.sv uvm/system/system_uvm_pkg.sv \
  uvm/system/system_tests_pkg.sv uvm/system/tb_system_top.sv
TB_DEPS := $(shell find uvm hostlink/uvm tile/uvm/design -name "*.sv") cluster/uvm/sva/cluster_sva.sv \
  tile/uvm/sva/tile_sva.sv
UVM_BIN := $(DBUILD)/uvm/Vtb_system_top
TESTS   := sys_smoke_test sys_random_test sys_ratio_test sys_slow_host_test sys_run_test \
  sys_reset_test sys_error_test sys_neighbour_test sys_closure_test
TEST    ?= sys_smoke_test

define uvm_build   # $(1) = output directory, $(2) = extra defines
	@test -f $(UVM_HOME)/uvm_pkg.sv || \
	  (echo "UVM sources not found at $(UVM_HOME); run tools/setup_tools.sh or set UVM_HOME"; false)
	@mkdir -p $(1)
	@echo "verilator: building the UVM testbench for acc$(SPLIT), log in $(1)/build.log"
	@$(VERILATOR) $(UVM_FLAGS) $(2) --top-module tb_system_top -Mdir $(1) $(UVM_HOME)/uvm_pkg.sv \
	  $(firstword $(RTL)) $(DBUILD)/cluster_map_pkg.sv $(filter-out $(firstword $(RTL)),$(RTL)) $(ACC_SRCS) \
	  $(TB_SRCS) > $(1)/build.log 2>&1 || (grep -m 20 -A3 '%Error' $(1)/build.log; false)
endef

.PHONY: uvm-build sim regress regress-one
uvm-build: $(UVM_BIN) ## build the UVM testbench for SPLIT

$(UVM_BIN): $(DBUILD)/xchg.hex $(RTL) $(TB_DEPS)
	$(call uvm_build,$(DBUILD)/uvm,)

sim: $(UVM_BIN) ## run one test: make sim TEST=sys_ratio_test SPLIT=3 SEED=7
	@$(PYTHON) tools/regress.py --bin $(UVM_BIN) --prog $(DBUILD) --logs $(DBUILD)/logs \
	  --seed $(SEED) $(TEST)

regress: ## every test on both splits (acc2, acc3)
	@for s in $(SPLITS); do \
	  echo "acc split over $$s tiles:"; \
	  $(MAKE) --no-print-directory regress-one SPLIT=$$s || exit 1; \
	done

regress-one: $(UVM_BIN)
	@$(PYTHON) tools/regress.py --bin $(UVM_BIN) --prog $(DBUILD) --logs $(DBUILD)/logs \
	  --seed $(SEED) $(TESTS)

# ---- Measurements -----------------------------------------------------------------------------
# sys_perf_test on both splits at host:cluster clock periods (ns) 10:10 and 30:10.
PERF_CLOCKS ?= 10:10 30:10

.PHONY: perf perf-one
perf: ## cluster clocks per simulated cycle through the link, 2 and 3 tiles, host clock = and 3x slower
	@for s in $(SPLITS); do $(MAKE) --no-print-directory perf-one SPLIT=$$s || exit 1; done

perf-one: $(UVM_BIN)
	@mkdir -p $(DBUILD)/perf
	@for c in $(PERF_CLOCKS); do \
	  h=$${c%%:*}; k=$${c##*:}; log=$(DBUILD)/perf/perf_$$h-$$k.log; \
	  $(UVM_BIN) +UVM_TESTNAME=sys_perf_test +SEED=$(SEED) +verilator+seed+$(SEED) +PROG=$(DBUILD) \
	    +HOST_NS=$$h +CLUSTER_NS=$$k > $$log 2>&1; \
	  echo "acc$(SPLIT), host clock $$h ns, cluster clock $$k ns:"; \
	  grep -h 'UVM_INFO.*\[PERF\] ' $$log | sed -e 's/^UVM_INFO.*\[PERF\] /  /'; \
	  grep -q 'UVM_ERROR :    0' $$log || { echo "  errors, see $$log"; exit 1; }; \
	done

# ---- Planted wiring bugs (BUG_* in rtl/system_pkg.sv): one build each, the tests must catch each --
MUT_TESTS ?= sys_random_test sys_run_test sys_neighbour_test
MUTANTS   ?= 001 010 100

.PHONY: mutants mutant-one
mutants: ## the system with each planted wiring bug in turn (acc2); the tests must catch every one
	@for m in $(MUTANTS); do \
	  $(MAKE) --no-print-directory mutant-one MUT_MASK=$$m || exit 1; \
	done

MUT_DIR := $(DBUILD)/mut_$(MUT_MASK)

mutant-one: $(DBUILD)/xchg.hex
	@echo "planted bug mask $(MUT_MASK):"
	$(call uvm_build,$(MUT_DIR)/uvm,"+define+SYSTEM_BUGS=3'b$(MUT_MASK)")
	@$(PYTHON) tools/regress.py --expect-mismatch --bin $(MUT_DIR)/uvm/Vtb_system_top --prog $(DBUILD) \
	  --logs $(MUT_DIR)/logs --seed $(SEED) $(MUT_TESTS)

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
	@tools/fmax.sh system rtl/system.f build/fmax -- -G TILES=2

.PHONY: clean
clean: ## delete build/
	rm -rf build

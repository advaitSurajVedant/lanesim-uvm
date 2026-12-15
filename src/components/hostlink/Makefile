# The hostlink's build. Run `make help` for the targets.

SEED      ?= 1
# AW=<n> builds every target for a machine with that row address width (hostlink_pkg::ROW_AW and
# tile_pkg::AW, set by the macro LANESIM_AW), 10 to 12, under build/aw<n>/. Without it, or with
# 10, AW is the default, 10, and every path and command is build/... as it is without AW.
AW        ?= 10
ifeq ($(AW),10)
  B       := build
  AW_VLT  :=
  AW_SYN  :=
else
  B       := build/aw$(AW)
  AW_VLT  := +define+LANESIM_AW=$(AW)
  AW_SYN  := -- -D LANESIM_AW=$(AW)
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

# The hostlink's RTL, in compile order. rtl/hostlink.f is the one list; the tools read it too.
# It holds hostlink and hostlink_regs, the register front-end, two tops side by side.
RTL := $(addprefix rtl/,$(shell cat rtl/hostlink.f))
# hostlink_regs in front of hostlink, with registers on the bus ports, for synthesis and place and
# route only (syn/hostlink_regs_pair.sv).
PAIR_F := syn/hostlink_regs_pair.f

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-11s %s\n", $$1, $$2}'

# ---- UVM: the hostlink between a host and a cluster model --------------------------------------
VLT_QUIET := -Wno-fatal -Wno-lint -Wno-style
# -Werror-USERFATAL: a build-time check that fails ($fatal in a generate) stops the build.
UVM_FLAGS := --binary -j $(JOBS) --assert --timing --timescale 1ns/1ps $(VLT_QUIET) -Wno-SYMRSVDWORD \
  -Wno-ZERODLY -Wno-CONSTRAINTIGN -Werror-USERFATAL +define+UVM_NO_DPI +define+LANESIM_UVM +incdir+$(UVM_HOME) $(AW_VLT)

UVM_BIN := $(B)/uvm/Vtb_hostlink_top
# The cluster model takes its row read latency from the cluster's package.
TB_SRCS := ../tile/rtl/tile_pkg.sv ../cluster/rtl/cluster_pkg.sv uvm/hostlink_if.sv uvm/sva/hostlink_sva.sv uvm/hostlink/hostlink_uvm_pkg.sv uvm/hostlink/hostlink_tests_pkg.sv \
  uvm/hostlink/tb_hostlink_top.sv
TESTS   := hostlink_smoke_test hostlink_traffic_test hostlink_ratio_test hostlink_backpressure_test \
  hostlink_reset_test hostlink_cmds_test hostlink_order_test hostlink_burst_test hostlink_run_test \
  hostlink_cycles_test hostlink_load_test hostlink_closure_test
TEST    ?= hostlink_smoke_test

# The register front-end level: hostlink_regs in front of hostlink, a bus agent for the CPU.
REGS_BIN   := $(B)/uvm_regs/Vtb_hostlink_regs_top
REGS_SRCS  := ../tile/rtl/tile_pkg.sv ../cluster/rtl/cluster_pkg.sv uvm/hostlink_if.sv uvm/hostlink_regs_if.sv \
  uvm/sva/hostlink_sva.sv uvm/sva/hostlink_regs_sva.sv uvm/hostlink/hostlink_uvm_pkg.sv uvm/hostlink/hostlink_tests_pkg.sv \
  uvm/regs/hostlink_regs_uvm_pkg.sv uvm/regs/hostlink_regs_tests_pkg.sv uvm/regs/tb_hostlink_regs_top.sv
REGS_TESTS := hostlink_regs_smoke_test hostlink_regs_traffic_test hostlink_regs_wait_test hostlink_regs_poll_test \
  hostlink_regs_reset_test hostlink_regs_access_test hostlink_regs_closure_test

define uvm_build   # $(1) = output directory, $(2) = extra defines, $(3) = top (default tb_hostlink_top), $(4) = sources
	@test -f $(UVM_HOME)/uvm_pkg.sv || \
	  (echo "UVM sources not found at $(UVM_HOME); run tools/setup_tools.sh or set UVM_HOME"; false)
	@mkdir -p $(1)
	@echo "verilator: building the UVM testbench $(or $(3),tb_hostlink_top), log in $(1)/build.log"
	@$(VERILATOR) $(UVM_FLAGS) $(2) --top-module $(or $(3),tb_hostlink_top) -Mdir $(1) \
	  $(UVM_HOME)/uvm_pkg.sv $(RTL) $(or $(4),$(TB_SRCS)) > $(1)/build.log 2>&1 \
	  || (grep -m 20 -A3 '%Error' $(1)/build.log; false)
endef

.PHONY: uvm-build sim regress
uvm-build: $(UVM_BIN) ## build the UVM testbench

$(UVM_BIN): $(RTL) $(TB_SRCS) $(shell find uvm -name "*.sv")
	$(call uvm_build,$(B)/uvm,)

sim: $(UVM_BIN) ## run one UVM test: make sim TEST=hostlink_ratio_test SEED=7
	@$(PYTHON) ../../../tools/regress.py --bin $(UVM_BIN) --logs $(B)/logs --seed $(SEED) $(TEST)

regress: $(UVM_BIN) $(REGS_BIN) ## run every UVM test: the link level, then the register front-end level
	@echo "link level (tb_hostlink_top):"
	@$(PYTHON) ../../../tools/regress.py --bin $(UVM_BIN) --logs $(B)/logs --seed $(SEED) $(TESTS)
	@echo "register front-end level (tb_hostlink_regs_top):"
	@$(PYTHON) ../../../tools/regress.py --bin $(REGS_BIN) --logs $(B)/logs_regs --seed $(SEED) $(REGS_TESTS)

.PHONY: uvm-build-regs sim-regs regress-regs
uvm-build-regs: $(REGS_BIN) ## build the testbench of the register front-end level

$(REGS_BIN): $(RTL) $(REGS_SRCS) $(shell find uvm -name "*.sv")
	$(call uvm_build,$(B)/uvm_regs,,tb_hostlink_regs_top,$(REGS_SRCS))

sim-regs: $(REGS_BIN) ## run one test of the register front-end level: make sim-regs TEST=hostlink_regs_wait_test
	@$(PYTHON) ../../../tools/regress.py --bin $(REGS_BIN) --logs $(B)/logs_regs --seed $(SEED) $(TEST)

regress-regs: $(REGS_BIN) ## run the tests of the register front-end level only
	@$(PYTHON) ../../../tools/regress.py --bin $(REGS_BIN) --logs $(B)/logs_regs --seed $(SEED) $(REGS_TESTS)

# ---- Code coverage of the RTL: lines and toggles, both levels ----------------------------------
# Separate builds of both testbenches with Verilator's line and toggle coverage in build/cov/
# (coverage slows the simulation, so the normal builds stay without it). Every test of `make
# regress` runs once on SEED and writes one data file into build/cov/data/; tools/coverage.py
# merges them and prints the table for the files of rtl/hostlink.f. Every point must be hit or
# listed with its reason in uvm/coverage_exclude.txt: a point that is neither (build/cov/holes.txt),
# a stale exclusion or a failed build or test fails the target.
COV_FLAGS := --coverage-line --coverage-toggle
COV_DIR   := $(B)/cov
COV_BIN   := $(COV_DIR)/uvm/Vtb_hostlink_top
COV_REGS  := $(COV_DIR)/uvm_regs/Vtb_hostlink_regs_top
# $(1) = tests: one data file per test and seed, build/cov/data/<test>_s<seed>.dat
cov_args   = $(foreach t,$(1),--test-args $(t)=+verilator+coverage+file+$(COV_DIR)/data/$(t)_s{seed}.dat)

.PHONY: coverage
coverage: $(COV_BIN) $(COV_REGS) ## line and toggle coverage of the RTL over every regress test, both levels (build/cov/)
	@rm -rf $(COV_DIR)/data && mkdir -p $(COV_DIR)/data
	@echo "link level (tb_hostlink_top), coverage build:"
	@$(PYTHON) ../../../tools/regress.py --bin $(COV_BIN) --logs $(COV_DIR)/logs --seed $(SEED) \
	  $(call cov_args,$(TESTS)) $(TESTS)
	@echo "register front-end level (tb_hostlink_regs_top), coverage build:"
	@$(PYTHON) ../../../tools/regress.py --bin $(COV_REGS) --logs $(COV_DIR)/logs_regs --seed $(SEED) \
	  $(call cov_args,$(REGS_TESTS)) $(REGS_TESTS)
	@$(PYTHON) ../../../tools/coverage.py --flist rtl/hostlink.f --out $(COV_DIR) \
	  --exclude uvm/coverage_exclude.txt --strict \
	  --title "hostlink, regress (link and register front-end levels), SEED=$(SEED)" $(COV_DIR)/data/*.dat

$(COV_BIN): $(RTL) $(TB_SRCS) $(shell find uvm -name "*.sv")
	$(call uvm_build,$(COV_DIR)/uvm,$(COV_FLAGS))

$(COV_REGS): $(RTL) $(REGS_SRCS) $(shell find uvm -name "*.sv")
	$(call uvm_build,$(COV_DIR)/uvm_regs,$(COV_FLAGS),tb_hostlink_regs_top,$(REGS_SRCS))

# Measurements: hostlink_perf_test at host:cluster clock periods (ns) 10:10, 40:10, 10:40, 10:13.7.
PERF_CLOCKS ?= 10:10 40:10 10:40 10:13.7

.PHONY: perf
perf: $(UVM_BIN) ## READ latency, clocks per simulated cycle and per READ at 4 clock ratios (hostlink_perf_test)
	@mkdir -p $(B)/perf
	@for c in $(PERF_CLOCKS); do \
	  h=$${c%%:*}; k=$${c##*:}; log=$(B)/perf/perf_$$h-$$k.log; \
	  $(UVM_BIN) +UVM_TESTNAME=hostlink_perf_test +SEED=$(SEED) +verilator+seed+$(SEED) \
	    +HOST_NS=$$h +CLUSTER_NS=$$k > $$log 2>&1; \
	  echo "host clock $$h ns, cluster clock $$k ns:"; \
	  grep -h -E '\[PERF\] [^ ]|^  (cluster|host) clocks per' $$log \
	    | sed -e 's/^UVM_INFO.*\[PERF\] /  /' -e 's/^  \(cluster\|host\) /    \1 /'; \
	  $(PYTHON) ../../../tools/regress.py --check-log $$log || { echo "  errors, see $$log"; exit 1; }; \
	done

# The same measurements through hostlink_regs: hostlink_regs_perf_test at the same clocks, the bus
# back to back and at the CPU's pace of 5 clocks per access.
.PHONY: perf-regs
perf-regs: $(REGS_BIN) ## host clocks per WRITE, READ, RUN and per simulated cycle through hostlink_regs, 4 clock ratios
	@mkdir -p $(B)/perf
	@for c in $(PERF_CLOCKS); do \
	  h=$${c%%:*}; k=$${c##*:}; log=$(B)/perf/perf_regs_$$h-$$k.log; \
	  $(REGS_BIN) +UVM_TESTNAME=hostlink_regs_perf_test +SEED=$(SEED) +verilator+seed+$(SEED) \
	    +HOST_NS=$$h +CLUSTER_NS=$$k > $$log 2>&1; \
	  grep -h -E '\[PERF\] [^ ]|^  (host clocks|example)' $$log | sed -e 's/^UVM_INFO.*\[PERF\] //'; \
	  $(PYTHON) ../../../tools/regress.py --check-log $$log || { echo "  errors, see $$log"; exit 1; }; \
	done

# Planted bugs (BUG_* in rtl/hostlink_pkg.sv). Bits 0 to 8 are in hostlink: each mutant is the
# link level's testbench built with one bug and both of its tests must catch it, on every seed
# (make mutants SEED=1,2,3). The tests are the two below, except for BUG_SLOT (bit 5): that one
# needs a full return buffer, which random traffic reaches only on some seeds, so its tests are
# the two built to fill it. Bits 9 to 13 are in hostlink_regs: each is the register front-end
# level's testbench built with one bug, and both MUT_TESTS_REGS must catch it by a mismatch.
# Binary pointers still move every word right in a simulation, which has no metastability, so
# that one must be caught by the pointer assertion with no mismatch (--expect-bug); every other
# one by the scoreboard (--expect-mismatch). Each build is deleted once its tests have run; the
# logs stay in build/mut_<mask>/logs.
MUT_TESTS_DEFAULT       := hostlink_traffic_test hostlink_backpressure_test
MUT_TESTS_00000000100000 := hostlink_backpressure_test hostlink_burst_test
MUT_TESTS ?= $(or $(MUT_TESTS_$(MUT_MASK)),$(MUT_TESTS_DEFAULT))
MUTANTS   ?= 00000000000010 00000000000100 00000000001000 00000000010000 00000000100000 00000001000000 \
  00000010000000 00000100000000

.PHONY: mutants mutant-one mutant-regs-one
mutants: ## hostlink and hostlink_regs with each planted bug in turn; its two tests must catch each one
	@$(MAKE) --no-print-directory mutant-one MUT_MASK=00000000000001 MUT_EXPECT=--expect-bug
	@for m in $(MUTANTS); do \
	  $(MAKE) --no-print-directory mutant-one MUT_MASK=$$m MUT_EXPECT=--expect-mismatch || exit 1; \
	done
	@for m in $(MUTANTS_REGS); do \
	  $(MAKE) --no-print-directory mutant-regs-one MUT_MASK=$$m || exit 1; \
	done

MUT_DIR := $(B)/mut_$(MUT_MASK)

mutant-one:
	@echo "planted bug mask $(MUT_MASK):"
	$(call uvm_build,$(MUT_DIR)/uvm,"+define+HOSTLINK_BUG='b$(MUT_MASK)")
	@$(PYTHON) ../../../tools/regress.py $(MUT_EXPECT) --bin $(MUT_DIR)/uvm/Vtb_hostlink_top \
	  --logs $(MUT_DIR)/logs --seed $(SEED) $(MUT_TESTS); r=$$?; rm -rf $(MUT_DIR)/uvm; exit $$r

MUT_TESTS_REGS ?= hostlink_regs_traffic_test hostlink_regs_wait_test
MUTANTS_REGS   ?= 00001000000000 00010000000000 00100000000000 01000000000000 10000000000000

mutant-regs-one:
	@echo "planted bug mask $(MUT_MASK), register front-end level:"
	$(call uvm_build,$(MUT_DIR)/uvm_regs,"+define+HOSTLINK_BUG='b$(MUT_MASK)",tb_hostlink_regs_top,$(REGS_SRCS))
	@$(PYTHON) ../../../tools/regress.py --expect-mismatch --bin $(MUT_DIR)/uvm_regs/Vtb_hostlink_regs_top \
	  --logs $(MUT_DIR)/logs --seed $(SEED) $(MUT_TESTS_REGS); r=$$?; rm -rf $(MUT_DIR)/uvm_regs; exit $$r

# ---- Static checks: no simulation --------------------------------------------------------------
.PHONY: lint
# hostlink_regs and hostlink together (the pair) use every constant of hostlink_pkg. Each alone
# leaves the other's planted-bug constants unused, so those two runs allow unused parameters.
lint: ## Verilator lint of the RTL: hostlink_regs + hostlink, then each alone
	@$(VERILATOR) --lint-only -Wall $(AW_VLT) --top-module hostlink_regs_pair $(RTL) syn/hostlink_regs_pair.sv && \
	 $(VERILATOR) --lint-only -Wall $(AW_VLT) -Wno-UNUSEDPARAM --top-module hostlink $(RTL) && \
	 $(VERILATOR) --lint-only -Wall $(AW_VLT) -Wno-UNUSEDPARAM --top-module hostlink_regs $(RTL) && \
	 echo "lint: clean"

# ---- Synthesis: resource counts for an AMD 7-series FPGA ---------------------------------------
.PHONY: synth depth fmax
# $(1) = synth.sh's arguments: its summary row only (no header), with synth.sh's exit status, so a
# failed Yosys run fails the target.
define synth_row
	@out=$$(../../../tools/synth.sh $(1)) || { echo "$$out"; exit 1; }; echo "$$out" | tail -n 1
endef

synth: ## synthesize hostlink, hostlink_regs and the two together (synth_xilinx); print what each uses
	@../../../tools/synth.sh hostlink rtl/hostlink.f $(B)/synth $(AW_SYN)
	$(call synth_row,hostlink_regs rtl/hostlink.f $(B)/synth_regs $(AW_SYN))
	$(call synth_row,hostlink_regs_pair $(PAIR_F) $(B)/synth_pair $(AW_SYN))

# tools/depth.py takes no macro: depth is at AW = 10 only.
depth: ## gates on the longest path into every register: hostlink, then hostlink_regs + hostlink (unit delay, not timing)
	@$(if $(AW_VLT),echo "make depth: AW = 10 only (tools/depth.py takes no macro)"; false)
	@$(PYTHON) ../../../tools/depth.py --top hostlink --flist rtl/hostlink.f --out build/depth
	@$(PYTHON) ../../../tools/depth.py --top hostlink_regs_pair --flist $(PAIR_F) --out build/depth_pair
fmax: ## place and route for a Lattice ECP5-85 (nextpnr) and print the clock speeds: hostlink, then hostlink_regs + hostlink
	@../../../tools/fmax.sh hostlink rtl/hostlink.f $(B)/fmax $(AW_SYN)
	@../../../tools/fmax.sh hostlink_regs_pair $(PAIR_F) $(B)/fmax_pair $(AW_SYN)

.PHONY: clean
clean: ## delete build/
	rm -rf build

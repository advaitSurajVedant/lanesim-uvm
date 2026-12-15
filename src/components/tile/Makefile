# The tile's build. Run `make help` for the targets.
#
# Design-level targets work on one design, DESIGN (default acc). A design is a folder under
# uvm/designs/ with a design.mk that names its top module, its Verilog files and its UVM tests.
#
# AW=<n> builds every target for a tile with that row address width (tile_pkg::AW, set by the
# macro LANESIM_AW), 10 to 12, under build/aw<n>/. The compiler gets --aw <n>. synth and fmax also
# take 13 and 14 (the macro LANESIM_AW_TRIAL). Without it, or with 10, AW is the default, 10, and
# every path and command is build/... as it is without AW.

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
AW        ?= 10

ifeq ($(AW),10)
  B       := build
  AW_VLT  :=
  AW_SYN  :=
  AW_LSC  :=
else
  B       := build/aw$(AW)
  AW_VLT  := +define+LANESIM_AW=$(AW)
  AW_SYN  := -- -D LANESIM_AW=$(AW) -D LANESIM_AW_TRIAL
  AW_LSC  := --aw $(AW)
endif

# Use tools installed by ../../../tools/setup_tools.sh if they are there.
ifneq ($(wildcard $(TOOLS)/oss-cad-suite/bin/verilator),)
  export PATH := $(TOOLS)/oss-cad-suite/bin:$(PATH)
endif

include uvm/designs/$(DESIGN)/design.mk
BUILD := $(B)/$(DESIGN)
# The tile's RTL, in compile order. rtl/tile.f is the one list; the tools read it too.
RTL   := $(addprefix rtl/,$(shell cat rtl/tile.f))

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-11s %s\n", $$1, $$2}'

# ---- Compile a design into a tile program ------------------------------------------------------
COMPILER := $(wildcard ../compiler/*.py ../compiler/lanesim/*.py)

.PHONY: compile
compile: $(BUILD)/prog.hex ## compile the design (DESIGN=acc) into build/DESIGN/ and self-check it

$(BUILD)/prog.hex: $(SRCS) $(COMPILER)
	$(PYTHON) ../compiler/lsc.py --top $(TOP) --out $(BUILD) $(AW_LSC) $(SRCS)

VLT_QUIET := -Wno-fatal -Wno-lint -Wno-style
UVM_FLAGS := --binary -j $(JOBS) --assert --timing $(VLT_QUIET) -Wno-SYMRSVDWORD -Wno-ZERODLY \
  -Wno-CONSTRAINTIGN -Werror-USERFATAL +define+UVM_NO_DPI +define+LANESIM_UVM +incdir+$(UVM_HOME) $(AW_VLT)

# ---- Design-level UVM: 64 tests per run, every lane checked against the design's RTL -----------
UVM_BIN := $(BUILD)/uvm/Vtb_top
TB_SRCS := uvm/tile_if.sv uvm/design/ref_lanes_if.sv uvm/sva/tile_sva.sv $(DESIGN_SVA) \
  uvm/design/lanes_uvm_pkg.sv $(TESTS_PKG) uvm/design/tb_top.sv

.PHONY: uvm-build sim regress perf
uvm-build: $(UVM_BIN) ## build the design-level UVM testbench

define design_build   # $(1) = output directory, $(2) = extra flags
	@test -f $(UVM_HOME)/uvm_pkg.sv || \
	  (echo "UVM sources not found at $(UVM_HOME); run tools/setup_tools.sh or set UVM_HOME"; false)
	@mkdir -p $(1)
	@echo "verilator: building the UVM testbench for $(DESIGN), log in $(1)/build.log"
	@$(VERILATOR) $(UVM_FLAGS) $(2) +define+TESTS_PKG_NAME=$(TESTS_PKG_NAME) --top-module tb_top \
	  -Mdir $(1) $(UVM_HOME)/uvm_pkg.sv rtl/tile_pkg.sv $(BUILD)/design_map_pkg.sv \
	  $(filter-out rtl/tile_pkg.sv,$(RTL)) $(SRCS) $(BUILD)/ref_lanes.sv $(TB_SRCS) \
	  > $(1)/build.log 2>&1 || (grep -m 20 '%Error' $(1)/build.log; false)
endef

$(UVM_BIN): $(BUILD)/prog.hex $(RTL) $(SRCS) $(shell find uvm -name "*.sv")
	$(call design_build,$(BUILD)/uvm,)

sim: $(UVM_BIN) ## run one UVM test: make sim TEST=acc_random_test SEED=7
	@$(PYTHON) ../../../tools/regress.py --bin $(UVM_BIN) --prog $(BUILD)/prog.hex \
	  --logs $(BUILD)/logs --seed $(SEED) $(TEST)

regress: $(UVM_BIN) ## run every UVM test of the design
	@$(PYTHON) ../../../tools/regress.py --bin $(UVM_BIN) --prog $(BUILD)/prog.hex \
	  --logs $(BUILD)/logs --seed $(SEED) $(TESTS)

perf: ## tile clocks per simulated cycle of DESIGN, measured by the UVM driver (clk/cycle column)
	@$(MAKE) --no-print-directory sim TEST=$(firstword $(filter %random_test,$(TESTS)) $(TESTS))

# ---- Instruction-level UVM: the tile against the instruction-set model -------------------------
# MIN_DIST=n builds the tile, the model, the programs and the coverage for that MIN_DIST (1 to 6),
# in build/isa_md<n>/. Empty: the tile's default (tile_pkg), in build/isa/.
MIN_DIST  ?=
ISA_DIR   := $(B)/isa$(if $(MIN_DIST),_md$(MIN_DIST))
ISA_DEFS  := $(if $(MIN_DIST),+define+TILE_MIN_DIST=$(MIN_DIST))
ISA_BIN   := $(ISA_DIR)/uvm/Vtb_isa_top
ISA_SRCS  := $(RTL) uvm/tile_if.sv uvm/sva/tile_sva.sv uvm/isa/isa_gen_pkg.sv uvm/isa/isa_uvm_pkg.sv \
             uvm/isa/isa_tests_pkg.sv uvm/isa/tb_isa_top.sv
ISA_TESTS := isa_smoke_test isa_bypass_test isa_short_test isa_random_test isa_hazard_test \
             isa_ff_test isa_ffbase_test isa_host_test isa_port_test isa_dist_test isa_error_test \
             isa_count_test isa_top_test isa_closure_test
ISA_TEST  ?= isa_bypass_test

define isa_build   # $(1) = output directory, $(2) = extra defines
	@test -f $(UVM_HOME)/uvm_pkg.sv || \
	  (echo "UVM sources not found at $(UVM_HOME); run tools/setup_tools.sh or set UVM_HOME"; false)
	@mkdir -p $(1)
	@echo "verilator: building the instruction-level UVM testbench, log in $(1)/build.log"
	@$(VERILATOR) $(UVM_FLAGS) $(2) --top-module tb_isa_top -Mdir $(1) \
	  $(UVM_HOME)/uvm_pkg.sv $(ISA_SRCS) > $(1)/build.log 2>&1 \
	  || (grep -m 20 -A3 '%Error' $(1)/build.log; false)
endef

.PHONY: isa-build isa-sim isa-regress mutants mutant-one
isa-build: $(ISA_BIN) ## build the instruction-level UVM testbench

$(ISA_BIN): $(ISA_SRCS) $(shell find uvm/isa -name "*.sv")
	$(call isa_build,$(ISA_DIR)/uvm,$(ISA_DEFS))

isa-sim: $(ISA_BIN) ## run one instruction-level test: make isa-sim ISA_TEST=isa_hazard_test SEED=3
	@$(PYTHON) ../../../tools/regress.py --bin $(ISA_BIN) --logs $(ISA_DIR)/logs --seed $(SEED) $(ISA_TEST)

isa-regress: $(ISA_BIN) ## run every instruction-level test (MIN_DIST=n: a tile built with n)
	@$(PYTHON) ../../../tools/regress.py --bin $(ISA_BIN) --logs $(ISA_DIR)/logs --seed $(SEED) $(ISA_TESTS)

# Planted bugs (tile_pkg, parameter BUGS of tile), one build each, the tile's default MIN_DIST.
# Bit 1: no forwarding 4 slots back. Bit 2: none 5 slots back. Bit 3: a read closer than MIN_DIST
# does not set error. Bit 0: the row port answers a read one clock early. Bit 4: the top bit of a
# row's address is dropped on the way to the state memory. The tests named for each must report
# mismatches. Each build (about 700 MB) is deleted once its tests have run; the logs stay in
# build/isa_mut_<bugs>/logs.
MUT_TESTS_00010 := isa_bypass_test isa_hazard_test
MUT_TESTS_00100 := isa_bypass_test isa_hazard_test
MUT_TESTS_01000 := isa_bypass_test isa_dist_test
MUT_TESTS_00001 := isa_host_test isa_port_test
MUT_TESTS_10000 := isa_host_test isa_top_test
MUTANTS ?= 00010 00100 01000 00001 10000

mutants: ## each planted bug in turn (forwarding 4 and 5 back, the check, the row port, the top address bit); the tests must catch every one
	@for m in $(MUTANTS); do \
	  $(MAKE) --no-print-directory mutant-one MUT_BUGS=$$m || exit 1; \
	done

MUT_DIR := $(B)/isa_mut_$(MUT_BUGS)

mutant-one:
	@echo "planted bugs $(MUT_BUGS):"
	$(call isa_build,$(MUT_DIR)/uvm,"+define+TILE_BUGS=5'b$(MUT_BUGS)")
	@$(PYTHON) ../../../tools/regress.py --expect-mismatch --bin $(MUT_DIR)/uvm/Vtb_isa_top \
	  --logs $(MUT_DIR)/logs --seed $(SEED) $(MUT_TESTS_$(MUT_BUGS)); r=$$?; rm -rf $(MUT_DIR)/uvm; exit $$r

# ---- Planted bug in a design: its checks must catch it, and the tile must still match the RTL --
.PHONY: bug-demo
bug-demo: ## run acc_mixed_test on uvm/designs/acc_bug and show which lanes catch the bug
	@$(MAKE) --no-print-directory DESIGN=acc_bug uvm-build
	@$(PYTHON) ../../../tools/regress.py --expect-bug --bin $(B)/acc_bug/uvm/Vtb_top \
	  --prog $(B)/acc_bug/prog.hex --logs $(B)/acc_bug/logs acc_mixed_test

# ---- Planted fault: one wrong bit in the program; the scoreboard must notice -------------------
.PHONY: fault-demo
fault-demo: $(UVM_BIN) ## flip one truth-table bit in the program and show the scoreboard catch it
	@$(PYTHON) uvm/flip_bit.py $(BUILD)/prog.hex $(BUILD)/prog_fault.hex
	@$(PYTHON) ../../../tools/regress.py --expect-mismatch --bin $(UVM_BIN) --prog $(BUILD)/prog_fault.hex \
	  --logs $(BUILD)/logs_fault acc_mixed_test

# ---- Code coverage of the RTL: lines and toggles, both testbenches -----------------------------
# Separate builds with Verilator's line and toggle coverage in build/cov/ (coverage slows the
# simulation, so the normal builds stay without it). Every test of `make isa-regress` and of
# `make regress` (DESIGN) runs once on SEED and writes one data file into build/cov/data/;
# tools/coverage.py merges them and prints the table for the files of rtl/tile.f. Two more
# instruction-level builds, at MIN_DIST = 1 (every distance forwarded) and MIN_DIST = 6 (none
# forwarded, every distance checked), run ISA_TESTS but isa_count_test (it does not depend on
# MIN_DIST). Every point must be hit or listed with its reason in uvm/coverage_exclude.txt: a point
# that is neither (build/cov/holes.txt), a stale exclusion or a failed build or test fails the
# target. The exclusions name the last two entries of the low compare table (dec_ge_lo_tab) by
# their index at AW = 10, 31 and 30; with another AW they are renamed to 2^low - 1 and 2^low - 2
# (low = AW / 2, rounded down) in build/aw<n>/cov/coverage_exclude.txt.
COV_FLAGS := --coverage-line --coverage-toggle
COV_DIR   := $(B)/cov
ifeq ($(AW),10)
  COV_EXCL := uvm/coverage_exclude.txt
else
  COV_LO   := $(shell echo $$(( 1 << ($(AW) / 2) )))
  COV_EXCL := $(COV_DIR)/coverage_exclude.txt
endif
COV_ISA   := $(COV_DIR)/isa/uvm/Vtb_isa_top
COV_DES   := $(COV_DIR)/$(DESIGN)/uvm/Vtb_top
COV_MDS   := 1 6
COV_MD_TESTS := $(filter-out isa_count_test,$(ISA_TESTS))
# $(1) = tests, $(2) = tag: one data file per test and seed, build/cov/data/<test><tag>_s<seed>.dat
cov_args   = $(foreach t,$(1),--test-args $(t)=+verilator+coverage+file+$(COV_DIR)/data/$(t)$(2)_s{seed}.dat)

.PHONY: coverage
coverage: $(COV_ISA) $(foreach m,$(COV_MDS),$(COV_DIR)/isa_md$(m)/uvm/Vtb_isa_top) $(COV_DES) $(COV_EXCL) ## line and toggle coverage of the RTL: isa-regress (also at MIN_DIST 1 and 6) and regress (build/cov/)
	@rm -rf $(COV_DIR)/data && mkdir -p $(COV_DIR)/data
	@echo "instruction level, coverage build:"
	@$(PYTHON) ../../../tools/regress.py --bin $(COV_ISA) --logs $(COV_DIR)/isa/logs --seed $(SEED) \
	  $(call cov_args,$(ISA_TESTS)) $(ISA_TESTS)
	@for m in $(COV_MDS); do \
	  echo "instruction level, MIN_DIST=$$m, coverage build:"; \
	  $(PYTHON) ../../../tools/regress.py --bin $(COV_DIR)/isa_md$$m/uvm/Vtb_isa_top \
	    --logs $(COV_DIR)/isa_md$$m/logs --seed $(SEED) \
	    $(call cov_args,$(COV_MD_TESTS),_md$${m}) $(COV_MD_TESTS) || exit 1; \
	done
	@echo "design level ($(DESIGN)), coverage build:"
	@$(PYTHON) ../../../tools/regress.py --bin $(COV_DES) --prog $(BUILD)/prog.hex --logs $(COV_DIR)/$(DESIGN)/logs \
	  --seed $(SEED) $(call cov_args,$(TESTS)) $(TESTS)
	@$(PYTHON) ../../../tools/coverage.py --flist rtl/tile.f --out $(COV_DIR) \
	  --exclude $(COV_EXCL) --strict \
	  --title "tile, isa-regress (MIN_DIST default, 1, 6) + regress ($(DESIGN)), SEED=$(SEED)$(if $(AW_VLT),$(comma) AW=$(AW))" $(COV_DIR)/data/*.dat

comma := ,
$(COV_DIR)/coverage_exclude.txt: uvm/coverage_exclude.txt
	@mkdir -p $(COV_DIR)
	sed -e 's/dec_ge_lo_tab\[31\]/dec_ge_lo_tab[$(shell echo $$(( $(COV_LO) - 1 )))]/' \
	    -e 's/dec_ge_lo_tab\[30\]/dec_ge_lo_tab[$(shell echo $$(( $(COV_LO) - 2 )))]/' $< > $@

$(COV_ISA): $(ISA_SRCS) $(shell find uvm/isa -name "*.sv")
	$(call isa_build,$(COV_DIR)/isa/uvm,$(COV_FLAGS))

$(COV_DIR)/isa_md%/uvm/Vtb_isa_top: $(ISA_SRCS) $(shell find uvm/isa -name "*.sv")
	$(call isa_build,$(COV_DIR)/isa_md$*/uvm,$(COV_FLAGS) +define+TILE_MIN_DIST=$*)

$(COV_DES): $(BUILD)/prog.hex $(RTL) $(SRCS) $(shell find uvm -name "*.sv")
	$(call design_build,$(COV_DIR)/$(DESIGN)/uvm,$(COV_FLAGS))

# ---- Static checks: no simulation --------------------------------------------------------------
# Signals only tile_sva reads, and package constants only the testbench uses, are not reported.
.PHONY: lint
lint: ## Verilator lint of the RTL
	@$(VERILATOR) --lint-only -Wall -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM $(AW_VLT) --top-module tile $(RTL) \
	  && echo "lint: clean"

# ---- Synthesis: resource counts for an AMD 7-series FPGA ---------------------------------------
.PHONY: synth depth fmax
synth: ## synthesize the tile with Yosys (synth_xilinx) and print what it uses (AW 10 to 14)
	@../../../tools/synth.sh tile rtl/tile.f $(B)/synth $(AW_SYN)

# tools/depth.py and syn/tile_fwd_sweep.py take no macro: depth and fwd-sweep are at AW = 10 only.
depth: ## gates on the longest path into every register of the tile (unit delay, not timing)
	@$(if $(AW_VLT),echo "make depth: AW = 10 only (tools/depth.py takes no macro)"; false)
	@$(PYTHON) ../../../tools/depth.py --top tile --flist rtl/tile.f \
	  --swap tile_sdp_ram.sv=syn/tile_sdp_ram_stub.sv --out $(B)/depth

fmax: ## place and route the tile for a Lattice ECP5-85 (nextpnr) and print its clock speed (AW 10 to 14)
	@../../../tools/fmax.sh tile rtl/tile.f $(B)/fmax $(AW_SYN)

.PHONY: fwd-sweep
fwd-sweep: ## for MIN_DIST 1 to 6: LUTs, flip-flops, clock speed (2 seeds), program length of each test design
	@$(if $(AW_VLT),echo "make fwd-sweep: AW = 10 only (syn/tile_fwd_sweep.py takes no macro)"; false)
	@$(PYTHON) syn/tile_fwd_sweep.py --out $(B)/fwd_sweep

# ---- Design reviews: figures drawn from the compiled program -----------------------------------
# REVIEW defaults to the newest folder in docs/reviews (they are numbered 001-, 002-, ...).
REVIEW ?= $(lastword $(sort $(wildcard docs/reviews/[0-9]*)))

.PHONY: docs
docs: $(BUILD)/prog.hex ## draw the design's figures into the newest review (docs/reviews/)
	@test -n "$(REVIEW)" || (echo "no review folder in docs/reviews/; see docs/reviews/README.md"; false)
	@$(PYTHON) ../compiler/docgen.py --build $(BUILD) --out $(REVIEW)/generated $(AW_LSC)

.PHONY: clean
clean: ## delete build/
	rm -rf build

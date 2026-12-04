# LaneSim build. Run `make help` for the targets.
#
# Every target works on one design, DESIGN (default acc). A design is a folder under bench/designs/
# with a design.mk that names its top module, its Verilog files and its UVM tests package.

DESIGN    ?= acc
# v1, v0, or v2 (v2 runs programs compiled with lsc --banks 4, built in build/DESIGN_banks4)
TILE      ?= v1
# Empty: all of v1's bypass paths. 0 (or a 3-bit mask): build v1 without them (see lsc --latency).
V1_BYPASS ?=
TEST      ?= acc_mixed_test
SEED      ?= 1
# Parallel C++ jobs for Verilator builds. The UVM build has a few files that each need about
# 2 GB of RAM to compile, so this stays at 4 or fewer.
JOBS      ?= $(shell n=$$(nproc 2>/dev/null || echo 4); [ $$n -gt 4 ] && n=4; echo $$n)
TOOLS     ?= $(HOME)/tools
UVM_HOME  ?= $(TOOLS)/uvm-2017-1.0/src
VERILATOR ?= verilator
PYTHON    ?= python3

# Use tools installed by bench/setup_tools.sh if they are there.
ifneq ($(wildcard $(TOOLS)/oss-cad-suite/bin/verilator),)
  export PATH := $(TOOLS)/oss-cad-suite/bin:$(PATH)
endif

include bench/designs/$(DESIGN)/design.mk
BSUF  := $(if $(filter v2,$(TILE)),_banks4,)
BUILD := build/$(DESIGN)$(BSUF)
LSC_FLAGS := $(if $(filter v2,$(TILE)),--banks 4,)
RTL   := rtl/lanesim_pkg.sv rtl/lanesim_sdp_ram.sv rtl/lanesim_tile_v0.sv rtl/lanesim_tile_v1.sv \
         rtl/lanesim_tile_v2.sv bench/lanesim_tile_v0_sync.sv

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-11s %s\n", $$1, $$2}'

# ---- Compile a design into a tile program ------------------------------------------------------
COMPILER := $(wildcard ../compiler/*.py ../compiler/lanesim/*.py)

.PHONY: compile
compile: $(BUILD)/prog.hex ## compile the design (DESIGN=acc) into build/DESIGN/ and self-check it

$(BUILD)/prog.hex: $(SRCS) $(COMPILER)
	$(PYTHON) ../compiler/lsc.py --top $(TOP) --out $(BUILD) $(LSC_FLAGS) $(SRCS)

.PHONY: fuzz-banks
fuzz-banks: ## compile 300 random netlists with --banks 4; each must keep the bank rule and match
	@cd ../compiler && $(PYTHON) fuzz_banks.py --n 300 --seed $(SEED) | tail -3

# ---- Smoke test: plain SystemVerilog, no UVM --------------------------------------------------
VLT_QUIET := -Wno-fatal -Wno-lint -Wno-style

.PHONY: smoke
smoke: $(BUILD)/prog.hex ## run the accumulator on the tile for 20 cycles x 64 lanes, no UVM
	@mkdir -p $(BUILD)/smoke
	@$(VERILATOR) --binary -j $(JOBS) --assert $(VLT_QUIET) --top-module acc_smoke_tb \
	  -Mdir $(BUILD)/smoke rtl/lanesim_pkg.sv $(BUILD)/design_map_pkg.sv rtl/lanesim_tile_v0.sv \
	  bench/acc_smoke_tb.sv > $(BUILD)/smoke/build.log 2>&1 || (tail -30 $(BUILD)/smoke/build.log; false)
	$(BUILD)/smoke/Vacc_smoke_tb +PROG=$(BUILD)/prog.hex

# ---- v1 against v0, no UVM: random programs, every row compared after every run ---------------
V1_RTL    := rtl/lanesim_pkg.sv rtl/lanesim_sdp_ram.sv rtl/lanesim_tile_v0.sv rtl/lanesim_tile_v1.sv \
             rtl/lanesim_tile_v2.sv bench/lanesim_tile_v0_sync.sv
LOCK_SRCS := $(V1_RTL) uvm/sva/tile_v1_sva.sv uvm/sva/tile_v2_sva.sv uvm/isa/isa_gen_pkg.sv bench/v1_lockstep_tb.sv
LOCK_VL    = $(VERILATOR) --binary -j $(JOBS) --timing --assert $(VLT_QUIET)
PROGS     ?= 200

.PHONY: lockstep lockstep-v2 mutant-lockstep mutant-lockstep-v2
lockstep: ## v1 vs v0 on PROGS random programs (default 200), no UVM, builds in seconds
	@mkdir -p build/lockstep
	@$(LOCK_VL) --top-module v1_lockstep_tb \
	  -Mdir build/lockstep $(LOCK_SRCS) > build/lockstep/build.log 2>&1 \
	  || (grep -m 20 -A3 '%Error' build/lockstep/build.log; false)
	build/lockstep/Vv1_lockstep_tb +PROGS=$(PROGS) +verilator+seed+$(SEED) | grep -v '^- '

lockstep-v2: ## v2 vs v0 on PROGS random programs that keep v2's bank rule
	@mkdir -p build/lockstep_v2
	@$(LOCK_VL) +define+LOCK_V2 --top-module v1_lockstep_tb \
	  -Mdir build/lockstep_v2 $(LOCK_SRCS) > build/lockstep_v2/build.log 2>&1 \
	  || (grep -m 20 -A3 '%Error' build/lockstep_v2/build.log; false)
	build/lockstep_v2/Vv1_lockstep_tb +PROGS=$(PROGS) +verilator+seed+$(SEED) | grep -v '^- '

# Each mutant switches off some bypass paths (bit 0: 1 slot old, bit 1: 2, bit 2: 3).
MUTANTS ?= 110 101 011 000
# v2: bit d-1 forwards results d slots old (d = 1..5)
MUTANTS_V2 ?= 11110 11101 11011 10111 01111 00000

mutant-lockstep: ## v1 with each bypass path switched off in turn: the bench must catch every one
	@for m in $(MUTANTS); do \
	  bench/mutant.sh v1 "$$m" "$(PROGS)" "$(LOCK_VL)" $(LOCK_SRCS) || exit 1; \
	done

mutant-lockstep-v2: ## v2 with each forwarding path switched off in turn
	@for m in $(MUTANTS_V2); do \
	  bench/mutant.sh v2 "$$m" "$(PROGS)" "$(LOCK_VL)" $(LOCK_SRCS) || exit 1; \
	done

# ---- UVM testbench: 64 tests per run, every lane checked against the RTL -----------------------
TILE_DIR := uvm_$(TILE)$(if $(V1_BYPASS),_bypass$(V1_BYPASS),)
UVM_BIN := $(BUILD)/$(TILE_DIR)/Vtb_top
TB_SRCS := uvm/lanesim_if.sv uvm/design/ref_lanes_if.sv uvm/sva/tile_sva.sv uvm/sva/tile_v1_sva.sv uvm/sva/tile_v2_sva.sv $(DESIGN_SVA) \
  uvm/design/lanes_uvm_pkg.sv $(TESTS_PKG) uvm/design/tb_top.sv
UVM_FLAGS := --binary -j $(JOBS) --assert --timing $(VLT_QUIET) -Wno-SYMRSVDWORD -Wno-ZERODLY \
  -Wno-CONSTRAINTIGN +define+UVM_NO_DPI +define+LANESIM_UVM +incdir+$(UVM_HOME)
TILE_DEF := $(if $(filter v0,$(TILE)),+define+LANESIM_TILE_V0,) \
            $(if $(filter v2,$(TILE)),+define+LANESIM_TILE_V2,) \
            $(if $(V1_BYPASS),+define+V1_BYPASS=$(V1_BYPASS),)

.PHONY: uvm-build sim regress
uvm-build: $(UVM_BIN) ## build the design-level UVM testbench on TILE=v1 (or v0, v2)

$(UVM_BIN): $(BUILD)/prog.hex $(RTL) $(SRCS) $(shell find uvm -name "*.sv")
	@test -f $(UVM_HOME)/uvm_pkg.sv || \
	  (echo "UVM sources not found at $(UVM_HOME); run bench/setup_tools.sh or set UVM_HOME"; false)
	@mkdir -p $(BUILD)/$(TILE_DIR)
	@echo "verilator: building the UVM testbench for $(DESIGN) on the $(TILE) tile, log in $(BUILD)/$(TILE_DIR)/build.log"
	@$(VERILATOR) $(UVM_FLAGS) $(TILE_DEF) +define+TESTS_PKG_NAME=$(TESTS_PKG_NAME) --top-module tb_top \
	  -Mdir $(BUILD)/$(TILE_DIR) $(UVM_HOME)/uvm_pkg.sv rtl/lanesim_pkg.sv $(BUILD)/design_map_pkg.sv \
	  $(filter-out rtl/lanesim_pkg.sv,$(RTL)) $(SRCS) $(BUILD)/ref_lanes.sv $(TB_SRCS) \
	  > $(BUILD)/$(TILE_DIR)/build.log 2>&1 || (grep -m 20 '%Error' $(BUILD)/$(TILE_DIR)/build.log; false)

sim: $(UVM_BIN) ## run one UVM test: make sim TEST=acc_random_test SEED=7
	@$(PYTHON) bench/regress.py --bin $(UVM_BIN) --prog $(BUILD)/prog.hex \
	  --logs $(BUILD)/logs_$(TILE_DIR) --seed $(SEED) $(TEST)

regress: $(UVM_BIN) ## run every UVM test of the design
	@$(PYTHON) bench/regress.py --bin $(UVM_BIN) --prog $(BUILD)/prog.hex \
	  --logs $(BUILD)/logs_$(TILE_DIR) --seed $(SEED) $(TESTS)

# ---- Instruction-level UVM: v1 against v0 and the ISA model, directed and random programs -----
ISA_BIN   := build/isa/uvm/Vtb_isa_top
ISA_SRCS  := $(V1_RTL) uvm/lanesim_if.sv uvm/sva/tile_v1_sva.sv uvm/sva/tile_v2_sva.sv uvm/isa/isa_gen_pkg.sv uvm/isa/isa_uvm_pkg.sv \
             uvm/isa/isa_tests_pkg.sv uvm/isa/tb_isa_top.sv
ISA_TESTS := isa_smoke_test isa_bypass_test isa_short_test isa_random_test isa_hazard_test \
             isa_ff_test isa_host_test isa_error_test isa_closure_test
ISA_TEST  ?= isa_bypass_test

define isa_build   # $(1) = output directory, $(2) = extra defines
	@test -f $(UVM_HOME)/uvm_pkg.sv || \
	  (echo "UVM sources not found at $(UVM_HOME); run bench/setup_tools.sh or set UVM_HOME"; false)
	@mkdir -p $(1)
	@echo "verilator: building the instruction-level UVM testbench, log in $(1)/build.log"
	@$(VERILATOR) $(UVM_FLAGS) +define+LANESIM_UVM $(2) --top-module tb_isa_top -Mdir $(1) \
	  $(UVM_HOME)/uvm_pkg.sv $(ISA_SRCS) > $(1)/build.log 2>&1 \
	  || (grep -m 20 -A3 '%Error' $(1)/build.log; false)
endef

.PHONY: isa-build isa-sim isa-regress mutant-demo isa-build-v2 isa-sim-v2 isa-regress-v2 mutant-demo-v2
isa-build: $(ISA_BIN) ## build the instruction-level UVM testbench (v0 + v1 side by side)

$(ISA_BIN): $(V1_RTL) $(ISA_SRCS)
	$(call isa_build,build/isa/uvm,)

isa-sim: $(ISA_BIN) ## run one instruction-level test: make isa-sim ISA_TEST=isa_hazard_test SEED=3
	@$(PYTHON) bench/regress.py --bin $(ISA_BIN) --logs build/isa/logs --seed $(SEED) $(ISA_TEST)

isa-regress: $(ISA_BIN) ## run every instruction-level test
	@$(PYTHON) bench/regress.py --bin $(ISA_BIN) --logs build/isa/logs --seed $(SEED) $(ISA_TESTS)

mutant-demo: ## build v1 with its bypass switched off; the bypass and hazard tests must catch it
	$(call isa_build,build/isa_nobypass/uvm,+define+V1_BYPASS=0)
	@$(PYTHON) bench/regress.py --expect-mismatch --bin build/isa_nobypass/uvm/Vtb_isa_top \
	  --logs build/isa_nobypass/logs --seed $(SEED) isa_bypass_test isa_hazard_test

# The same tests with v2 as the tile under test (the programs keep v2's bank rule)
ISA3_BIN := build/isa_v2/uvm/Vtb_isa_top

isa-build-v2: $(ISA3_BIN) ## build the instruction-level UVM testbench with v2 in place of v1

$(ISA3_BIN): $(V1_RTL) $(ISA_SRCS)
	$(call isa_build,build/isa_v2/uvm,+define+ISA_V2)

isa-sim-v2: $(ISA3_BIN) ## run one instruction-level test on v2
	@$(PYTHON) bench/regress.py --bin $(ISA3_BIN) --logs build/isa_v2/logs --seed $(SEED) $(ISA_TEST)

isa-regress-v2: $(ISA3_BIN) ## run every instruction-level test on v2
	@$(PYTHON) bench/regress.py --bin $(ISA3_BIN) --logs build/isa_v2/logs --seed $(SEED) $(ISA_TESTS)

mutant-demo-v2: ## build v2 with its forwarding switched off; the bypass and hazard tests must catch it
	$(call isa_build,build/isa_v2_nofwd/uvm,+define+ISA_V2 +define+V2_FWD=0)
	@$(PYTHON) bench/regress.py --expect-mismatch --bin build/isa_v2_nofwd/uvm/Vtb_isa_top \
	  --logs build/isa_v2_nofwd/logs --seed $(SEED) isa_bypass_test isa_hazard_test

# ---- Planted bug: the checks must catch it, and the tile must still match the RTL --------------
.PHONY: bug-demo
bug-demo: ## run acc_mixed_test on bench/designs/acc_bug and show which lanes catch the bug
	@$(MAKE) --no-print-directory DESIGN=acc_bug uvm-build
	@$(PYTHON) bench/regress.py --expect-bug --bin build/acc_bug$(BSUF)/$(TILE_DIR)/Vtb_top \
	  --prog build/acc_bug$(BSUF)/prog.hex --logs build/acc_bug$(BSUF)/logs acc_mixed_test

# ---- Planted fault: one wrong bit in the program; the scoreboard must notice ------------------
.PHONY: fault-demo
fault-demo: $(UVM_BIN) ## flip one truth-table bit in the program and show the scoreboard catch it
	@$(PYTHON) bench/flip_bit.py $(BUILD)/prog.hex $(BUILD)/prog_fault.hex
	@$(PYTHON) bench/regress.py --expect-mismatch --bin $(UVM_BIN) --prog $(BUILD)/prog_fault.hex \
	  --logs $(BUILD)/logs_fault acc_mixed_test

# ---- Synthesis: resource counts for an AMD 7-series FPGA ---------------------------------------
.PHONY: synth depth
synth: ## synthesize v0, v1 and v2 with Yosys (synth_xilinx) and compare what they use
	@bench/synth.sh

depth: ## gates on the longest path into every register of v1 and v2 (unit delay, not timing)
	@$(PYTHON) bench/depth.py

# ---- Design reviews: figures drawn from the compiled program -----------------------------------
# REVIEW defaults to the newest folder in docs/reviews (they are numbered 001-, 002-, ...).
REVIEW ?= $(lastword $(sort $(wildcard docs/reviews/[0-9]*)))

.PHONY: docs
docs: $(BUILD)/prog.hex ## draw the design's figures into the newest review (docs/reviews/)
	@test -n "$(REVIEW)" || (echo "no review folder in docs/reviews/; see docs/reviews/README.md"; false)
	@$(PYTHON) docs/scripts/docgen.py --build $(BUILD) --out $(REVIEW)/generated

.PHONY: clean
clean: ## delete build/
	rm -rf build

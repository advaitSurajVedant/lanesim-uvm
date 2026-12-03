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
RTL   := rtl/lanesim_pkg.sv tb/ref/lanesim_tile_v0.sv

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-11s %s\n", $$1, $$2}'

# ---- Compile a design into a tile program ------------------------------------------------------
COMPILER := $(wildcard compiler/*.py compiler/lanesim/*.py)

.PHONY: compile
compile: $(BUILD)/prog.hex ## compile the design (DESIGN=acc) into build/DESIGN/ and self-check it

$(BUILD)/prog.hex: $(SRCS) $(COMPILER)
	$(PYTHON) compiler/lsc.py --top $(TOP) --out $(BUILD) $(SRCS)

# ---- Smoke test: plain SystemVerilog, no UVM --------------------------------------------------
VLT_QUIET := -Wno-fatal -Wno-lint -Wno-style

.PHONY: smoke
smoke: $(BUILD)/prog.hex ## run the accumulator on the tile for 20 cycles x 64 lanes, no UVM
	@mkdir -p $(BUILD)/smoke
	@$(VERILATOR) --binary -j $(JOBS) --assert $(VLT_QUIET) --top-module acc_smoke_tb \
	  -Mdir $(BUILD)/smoke rtl/lanesim_pkg.sv $(BUILD)/design_map_pkg.sv tb/ref/lanesim_tile_v0.sv \
	  tb/acc_smoke_tb.sv > $(BUILD)/smoke/build.log 2>&1 || (tail -30 $(BUILD)/smoke/build.log; false)
	$(BUILD)/smoke/Vacc_smoke_tb +PROG=$(BUILD)/prog.hex

# ---- v2 against v0, no UVM: random programs, every row compared after every run ---------------
V2_RTL    := rtl/lanesim_pkg.sv rtl/lanesim_sdp_ram.sv tb/ref/lanesim_tile_v0.sv rtl/tile.sv \
             tb/lanesim_tile_v0_sync.sv
LOCK_SRCS := $(V2_RTL) tb/tile_v2_sva.sv tb/isa_gen_pkg.sv tb/v2_lockstep_tb.sv
PROGS     ?= 200

.PHONY: lockstep mutant-lockstep
lockstep: ## v2 vs v0 on PROGS random programs (default 200), no UVM, builds in seconds
	@mkdir -p build/lockstep
	@$(VERILATOR) --binary -j $(JOBS) --timing --assert $(VLT_QUIET) --top-module v2_lockstep_tb \
	  -Mdir build/lockstep $(LOCK_SRCS) > build/lockstep/build.log 2>&1 \
	  || (grep -m 20 -A3 '%Error' build/lockstep/build.log; false)
	build/lockstep/Vv2_lockstep_tb +PROGS=$(PROGS) +verilator+seed+$(SEED) | grep -v '^- '

mutant-lockstep: ## the same with v2's bypass switched off: the bench must find mismatches
	@mkdir -p build/lockstep_nobypass
	@$(VERILATOR) --binary -j $(JOBS) --timing --assert $(VLT_QUIET) +define+V2_BYPASS=0 \
	  --top-module v2_lockstep_tb -Mdir build/lockstep_nobypass $(LOCK_SRCS) \
	  > build/lockstep_nobypass/build.log 2>&1 || (grep -m 20 -A3 '%Error' build/lockstep_nobypass/build.log; false)
	@build/lockstep_nobypass/Vv2_lockstep_tb +PROGS=$(PROGS) | grep -v '^- ' | tail -4 \
	  | tee build/lockstep_nobypass/result.txt
	@grep -q 'LOCKSTEP FAILED' build/lockstep_nobypass/result.txt \
	  && echo "mutant caught: without the bypass v2 no longer matches v0" \
	  || (echo "mutant NOT caught"; false)

# ---- UVM testbench: 64 tests per run, every lane checked against the RTL -----------------------
UVM_BIN := $(BUILD)/uvm/Vtb_top
TB_SRCS := tb/lanesim_if.sv tb/tile_sva.sv $(DESIGN_SVA) tb/lanes_uvm_pkg.sv $(TESTS_PKG) tb/tb_top.sv
UVM_FLAGS := --binary -j $(JOBS) --assert --timing $(VLT_QUIET) -Wno-SYMRSVDWORD -Wno-ZERODLY \
  -Wno-CONSTRAINTIGN +define+UVM_NO_DPI +incdir+$(UVM_HOME) +incdir+tb

.PHONY: uvm-build sim regress
uvm-build: $(UVM_BIN) ## build the UVM testbench (a few minutes the first time)

$(UVM_BIN): $(BUILD)/prog.hex $(RTL) $(SRCS) $(wildcard tb/*.sv)
	@test -f $(UVM_HOME)/uvm_pkg.sv || \
	  (echo "UVM sources not found at $(UVM_HOME); run scripts/setup_tools.sh or set UVM_HOME"; false)
	@mkdir -p $(BUILD)/uvm
	@echo "verilator: building the UVM testbench for $(DESIGN), log in $(BUILD)/uvm/build.log"
	@$(VERILATOR) $(UVM_FLAGS) +define+TESTS_PKG_NAME=$(TESTS_PKG_NAME) --top-module tb_top \
	  -Mdir $(BUILD)/uvm $(UVM_HOME)/uvm_pkg.sv rtl/lanesim_pkg.sv $(BUILD)/design_map_pkg.sv \
	  tb/ref/lanesim_tile_v0.sv $(SRCS) $(BUILD)/ref_lanes.sv $(TB_SRCS) \
	  > $(BUILD)/uvm/build.log 2>&1 || (grep -m 20 '%Error' $(BUILD)/uvm/build.log; false)

sim: $(UVM_BIN) ## run one UVM test: make sim TEST=acc_random_test SEED=7
	@$(PYTHON) scripts/regress.py --bin $(UVM_BIN) --prog $(BUILD)/prog.hex \
	  --logs $(BUILD)/logs --seed $(SEED) $(TEST)

regress: $(UVM_BIN) ## run every UVM test of the design
	@$(PYTHON) scripts/regress.py --bin $(UVM_BIN) --prog $(BUILD)/prog.hex \
	  --logs $(BUILD)/logs --seed $(SEED) $(TESTS)

# ---- Planted bug: the checks must catch it, and the tile must still match the RTL --------------
.PHONY: bug-demo
bug-demo: ## run acc_mixed_test on designs/acc_bug and show which lanes catch the bug
	@$(MAKE) --no-print-directory DESIGN=acc_bug uvm-build
	@$(PYTHON) scripts/regress.py --expect-bug --bin build/acc_bug/uvm/Vtb_top \
	  --prog build/acc_bug/prog.hex --logs build/acc_bug/logs acc_mixed_test

# ---- Planted fault: one wrong bit in the program; the scoreboard must notice ------------------
.PHONY: fault-demo
fault-demo: $(UVM_BIN) ## flip one truth-table bit in the program and show the scoreboard catch it
	@$(PYTHON) scripts/flip_bit.py $(BUILD)/prog.hex $(BUILD)/prog_fault.hex
	@$(PYTHON) scripts/regress.py --expect-mismatch --bin $(UVM_BIN) --prog $(BUILD)/prog_fault.hex \
	  --logs $(BUILD)/logs_fault acc_mixed_test

# ---- Design reviews: figures drawn from the compiled program -----------------------------------
# REVIEW defaults to the newest folder in docs/reviews (they are numbered 001-, 002-, ...).
REVIEW ?= $(lastword $(sort $(wildcard docs/reviews/[0-9]*)))

.PHONY: docs
docs: $(BUILD)/prog.hex ## draw the design's figures into the newest review (docs/reviews/)
	@test -n "$(REVIEW)" || (echo "no review folder in docs/reviews/; see docs/reviews/README.md"; false)
	@$(PYTHON) scripts/docgen.py --build $(BUILD) --out $(REVIEW)/generated

.PHONY: clean
clean: ## delete build/
	rm -rf build

# The cpu's build. Run `make help` for the targets.

SEED      ?= 1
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

# The cpu's RTL, in compile order: the vendored core first, then the component's own files.
# rtl/cpu.f is the one list; the tools read it too.
RTL := $(addprefix rtl/,$(shell cat rtl/cpu.f))
# Lint configuration: the vendored core's warnings are off for that file only.
VLT := rtl/cpu_vendor.vlt

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-11s %s\n", $$1, $$2}'

# ---- Test programs: C and assembly in uvm/prog, built into hex files for the RAM ----------------
# riscv64-unknown-elf-gcc builds RV32I code with -march=rv32i -mabi=ilp32. One hex file per
# program: one 32-bit word per line, the whole 16 KB RAM from address 0. sw/ holds what every
# program for the cpu needs: the start code, the linker script and the register addresses.
RV_PREFIX ?= riscv64-unknown-elf-
RV_CC     := $(RV_PREFIX)gcc
RV_FLAGS  := -march=rv32i -mabi=ilp32 -O2 -ffreestanding -nostdlib -nostartfiles -mno-relax \
  -Wall -Wl,--no-warn-rwx-segments -T sw/cpu_link.ld -Isw
PROGS     := cpu_smoke cpu_selfcheck cpu_ram cpu_ext cpu_status cpu_fault cpu_perf cpu_stream
PROG_HEX  := $(addprefix build/prog/,$(addsuffix .hex,$(PROGS)))

.PHONY: progs
progs: $(PROG_HEX) ## build the test programs (needs riscv64-unknown-elf-gcc)

build/prog/%.elf: uvm/prog/%.* sw/cpu_start.S sw/cpu_link.ld sw/cpu.h uvm/prog/cpu_prog.h
	@command -v $(RV_CC) >/dev/null || \
	  (echo "$(RV_CC) not found: see tools/setup_tools.sh for how to install it"; false)
	@mkdir -p build/prog
	$(RV_CC) $(RV_FLAGS) -o $@ sw/cpu_start.S $(filter uvm/prog/$*.%,$^) -lgcc

.PRECIOUS: build/prog/%.elf
build/prog/%.hex: build/prog/%.elf
	$(RV_PREFIX)objcopy -O binary --pad-to=0x4000 --gap-fill=0 $< build/prog/$*.bin
	od -An -tx4 -v -w4 build/prog/$*.bin > $@
	$(RV_PREFIX)objdump -d $< > build/prog/$*.dis

# ---- UVM: the cpu with a bus responder and a model of the memory map ---------------------------
VLT_QUIET := -Wno-fatal -Wno-lint -Wno-style
# -Werror-USERFATAL: a build-time check that fails ($fatal in a generate) stops the build.
UVM_FLAGS := --binary -j $(JOBS) --assert --timing --timescale 1ns/1ps $(VLT_QUIET) -Wno-SYMRSVDWORD \
  -Wno-ZERODLY -Wno-CONSTRAINTIGN -Werror-USERFATAL +define+UVM_NO_DPI +define+LANESIM_UVM +incdir+$(UVM_HOME)

UVM_BIN := build/uvm/Vtb_cpu_top
TB_SRCS := uvm/cpu_if.sv uvm/sva/cpu_sva.sv uvm/cpu/cpu_uvm_pkg.sv uvm/cpu/cpu_tests_pkg.sv uvm/cpu/tb_cpu_top.sv
TESTS   := cpu_smoke_test cpu_selfcheck_test cpu_ram_test cpu_ext_test cpu_status_test \
  cpu_fault_test cpu_reset_test cpu_stream_test cpu_stream_reset_test \
  cpu_stream_ext_test cpu_closure_test
TEST    ?= cpu_smoke_test
# CORE_OPTS: -G options for the core's timing options in tb_cpu_top, for measurements only
CORE_OPTS ?=

define uvm_build   # $(1) = output directory, $(2) = extra defines
	@test -f $(UVM_HOME)/uvm_pkg.sv || \
	  (echo "UVM sources not found at $(UVM_HOME); run tools/setup_tools.sh or set UVM_HOME"; false)
	@mkdir -p $(1)
	@echo "verilator: building the UVM testbench, log in $(1)/build.log"
	@$(VERILATOR) $(UVM_FLAGS) $(2) $(CORE_OPTS) --top-module tb_cpu_top -Mdir $(1) \
	  $(UVM_HOME)/uvm_pkg.sv $(RTL) $(TB_SRCS) > $(1)/build.log 2>&1 \
	  || (grep -m 20 -A3 '%Error' $(1)/build.log; false)
endef

.PHONY: uvm-build sim regress
uvm-build: $(UVM_BIN) ## build the UVM testbench

$(UVM_BIN): $(RTL) $(TB_SRCS) $(shell find uvm -name "*.sv")
	$(call uvm_build,build/uvm,)

sim: $(UVM_BIN) progs ## run one UVM test: make sim TEST=cpu_ext_test SEED=7
	@$(PYTHON) ../../../tools/regress.py --bin $(UVM_BIN) --logs build/logs --seed $(SEED) $(TEST)

regress: $(UVM_BIN) progs ## run every UVM test
	@$(PYTHON) ../../../tools/regress.py --bin $(UVM_BIN) --logs build/logs --seed $(SEED) $(TESTS)

# ---- Code coverage of the RTL: lines and toggles --------------------------------------------------
# A separate build with Verilator's line and toggle coverage in build/cov/ (coverage slows the
# simulation, so the normal build stays without it). Every test of `make regress` runs once on SEED
# and writes one data file into build/cov/data/; tools/coverage.py merges them and prints the
# table for the files of rtl/cpu.f. The PicoRV32 core (vendor/) is third-party code: its row is
# marked as vendored and its holes are not listed. A second coverage build has the RAM_INIT the top
# level uses (cpu_smoke.hex in the RAM from time 0) and runs cpu_init_test. Every point of our RTL
# must be hit or listed with its reason in uvm/coverage_exclude.txt: a point that is neither
# (build/cov/holes.txt), a stale exclusion or a failed build or test fails the target.
COV_FLAGS := --coverage-line --coverage-toggle
COV_DIR   := build/cov
COV_BIN   := $(COV_DIR)/uvm/Vtb_cpu_top
COV_INIT  := $(COV_DIR)/uvm_init/Vtb_cpu_top
INIT_TESTS := cpu_init_test
# Verilator 5.055 rejects a function call in a sensitivity list (`@(posedge vif().clk)` in the
# testbench) once line coverage puts a counter in the function. So the coverage build switches
# coverage off for the testbench and UVM files (build/cov/tb_off.vlt); the RTL keeps it.
COV_VLT   := $(COV_DIR)/tb_off.vlt
# $(1) = tests: one data file per test and seed, build/cov/data/<test>_s<seed>.dat
cov_args   = $(foreach t,$(1),--test-args $(t)=+verilator+coverage+file+$(COV_DIR)/data/$(t)_s{seed}.dat)

.PHONY: coverage
coverage: $(COV_BIN) $(COV_INIT) progs ## line and toggle coverage of the RTL over every regress test and cpu_init_test (build/cov/)
	@rm -rf $(COV_DIR)/data && mkdir -p $(COV_DIR)/data
	@echo "RAM empty, programs loaded by the tests:"
	@$(PYTHON) ../../../tools/regress.py --bin $(COV_BIN) --logs $(COV_DIR)/logs --seed $(SEED) \
	  $(call cov_args,$(TESTS)) $(TESTS)
	@echo "RAM_INIT = build/prog/cpu_smoke.hex:"
	@$(PYTHON) ../../../tools/regress.py --bin $(COV_INIT) --logs $(COV_DIR)/logs_init --seed $(SEED) \
	  $(call cov_args,$(INIT_TESTS)) $(INIT_TESTS)
	@$(PYTHON) ../../../tools/coverage.py --flist rtl/cpu.f --vendored '*vendor/*' --out $(COV_DIR) \
	  --exclude uvm/coverage_exclude.txt --strict \
	  --title "cpu, regress and cpu_init_test (RAM_INIT), SEED=$(SEED)" $(COV_DIR)/data/*.dat

$(COV_VLT):
	@mkdir -p $(COV_DIR)
	@printf '`verilator_config\ncoverage_off -file "*uvm/*"\ncoverage_off -file "$(UVM_HOME)/*"\n' > $(COV_VLT)

$(COV_BIN): $(RTL) $(TB_SRCS) $(shell find uvm -name "*.sv") | $(COV_VLT)
	$(call uvm_build,$(COV_DIR)/uvm,$(COV_FLAGS) $(COV_VLT))

$(COV_INIT): $(RTL) $(TB_SRCS) $(shell find uvm -name "*.sv") | $(COV_VLT)
	$(call uvm_build,$(COV_DIR)/uvm_init,$(COV_FLAGS) $(COV_VLT) '-GRAM_INIT="build/prog/cpu_smoke.hex"')

# Clocks per instruction, by class (cpu_perf_test). CORE_OPTS measures another set of the core's
# options in its own build: make perf CORE_OPTS="-GBARREL_SHIFTER=0"
PERF_BIN := $(if $(CORE_OPTS),build/perf_uvm/Vtb_cpu_top,$(UVM_BIN))

.PHONY: perf
perf: progs ## clocks per instruction class (cpu_perf_test); CORE_OPTS="-G..." for other core options
	@if [ -n "$(CORE_OPTS)" ]; then $(MAKE) --no-print-directory perf-build; else $(MAKE) --no-print-directory uvm-build; fi
	@mkdir -p build/perf
	@$(PERF_BIN) +UVM_TESTNAME=cpu_perf_test +SEED=$(SEED) +verilator+seed+$(SEED) > build/perf/perf.log 2>&1; \
	  awk '/\[PERF\]/ { on = 1; next } on && /^$$/ { exit } on' build/perf/perf.log; \
	  $(PYTHON) ../../../tools/regress.py --check-log build/perf/perf.log || { echo "errors, see build/perf/perf.log"; exit 1; }

.PHONY: perf-build
perf-build:
	@rm -rf build/perf_uvm
	$(call uvm_build,build/perf_uvm,)

# Planted bugs (BUG_* in rtl/cpu_pkg.sv). Each mutant is the cpu built with one bug, and both of
# its tests must catch it with a scoreboard mismatch. Each build is deleted once its result is in.
MUT_000000001 := cpu_ram_test cpu_selfcheck_test
MUT_000000010 := cpu_ext_test cpu_reset_test
MUT_000000100 := cpu_ext_test cpu_reset_test
MUT_000001000 := cpu_status_test cpu_smoke_test
MUT_000010000 := cpu_fault_test cpu_ram_test
MUT_000100000 := cpu_ram_test cpu_fault_test
MUT_001000000 := cpu_fault_test cpu_reset_test
MUT_010000000 := cpu_stream_test cpu_stream_reset_test
MUT_100000000 := cpu_stream_test cpu_stream_ext_test
MUTANTS     ?= 000000001 000000010 000000100 000001000 000010000 000100000 001000000 010000000 \
  100000000

.PHONY: mutants mutant-one
mutants: progs ## the cpu with each planted bug in turn; two tests must catch each one
	@for m in $(MUTANTS); do \
	  $(MAKE) --no-print-directory mutant-one MUT_MASK=$$m || exit 1; \
	done

MUT_DIR := build/mut_$(MUT_MASK)

mutant-one: progs
	@echo "planted bug mask $(MUT_MASK):"
	$(call uvm_build,$(MUT_DIR)/uvm,"+define+CPU_BUGS=9'b$(MUT_MASK)")
	@$(PYTHON) ../../../tools/regress.py --expect-mismatch --bin $(MUT_DIR)/uvm/Vtb_cpu_top \
	  --logs $(MUT_DIR)/logs --seed $(SEED) $(MUT_$(MUT_MASK)); r=$$?; rm -rf $(MUT_DIR)/uvm; exit $$r

# ---- Static checks: no simulation --------------------------------------------------------------
.PHONY: lint
lint: ## Verilator lint of the RTL (-Wall for the component's own files)
	@$(VERILATOR) --lint-only -Wall --top-module cpu $(VLT) $(RTL) && echo "lint: clean"

# ---- Synthesis ---------------------------------------------------------------------------------
# FMAX_ARGS: read_slang arguments, for example "-G BARREL_SHIFTER=0" to measure a core option.
FMAX_ARGS ?=

.PHONY: synth fmax
synth: ## synthesize the cpu with Yosys (synth_xilinx) and print what it uses
	@../../../tools/synth.sh cpu rtl/cpu.f build/synth

fmax: ## place and route the cpu for a Lattice ECP5-85 (nextpnr) and print its clock speed
	@../../../tools/fmax.sh cpu rtl/cpu.f build/fmax $(if $(FMAX_ARGS),-- $(FMAX_ARGS))

.PHONY: clean
clean: ## delete build/
	rm -rf build

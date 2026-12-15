# The top level's build: src/rtl/system_cluster.sv (the cluster and its tiles), src/rtl/system.sv (the
# hostlink and system_cluster), src/rtl/lanesim.sv (the cpu, hostlink_regs and system), the firmware in
# src/fw/ and the tests of the components together in src/uvm/. Each component's own build is in its
# folder. Run `make help` for the targets.
#
# Four sets of UVM tests, each with its own target, all in `make regress`:
#   rows-regress    tiles + cluster, row level: the cluster's row-level environment
#                   (src/components/cluster/uvm/rows/) on system_cluster with TILES real tiles (default 3)
#   design-regress  tiles + cluster, design level (src/uvm/system_cluster/design/): the tile's
#                   accumulator split over SPLIT tiles (2 and 3), driven on the cluster's ports
#   sys-regress     through the hostlink (src/uvm/system/): the same split design, run by a
#                   controller through the hostlink on system
#   ls-regress      the machine (src/uvm/lanesim/): lanesim with the firmware, fed images of the
#                   accumulator and of mac12, judged against the design's RTL in Verilator (checks
#                   K0 to K5)
# One build per set and split or design, under build/rows<TILES>/, build/acc<SPLIT>/ and
# build/ls_<LS_DESIGN>/.
#
# AW=<n> builds every target for tiles with that row address width (tile_pkg::AW and
# hostlink_pkg::ROW_AW, set by the macro LANESIM_AW), 10 to 12, under build/aw<n>/: the macro goes
# to Verilator and to Yosys, --aw <n> to every lsc.py call, +IMG_DIR=build/aw<n> to the machine's
# tests. The firmware does not depend on AW: it stays in build/fw/, one file for every AW. Without
# AW, or with 10, every path and command is build/... as it is without AW.

SEED      ?= 1
TILES     ?= 3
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
  AW_SYN  := -D LANESIM_AW=$(AW)
  AW_LSC  := --aw $(AW)
endif

# Use tools installed by tools/setup_tools.sh if they are there.
ifneq ($(wildcard $(TOOLS)/oss-cad-suite/bin/verilator),)
  export PATH := $(TOOLS)/oss-cad-suite/bin:$(PATH)
endif

# The RTL in compile order. src/rtl/system.f (the hostlink, the cluster, the tiles) and
# src/rtl/system_cluster.f (the cluster and the tiles) are the lists; the tools read them too.
RTL    := $(addprefix src/rtl/,$(shell cat src/rtl/system.f))
SC_RTL := $(addprefix src/rtl/,$(shell cat src/rtl/system_cluster.f))
# src/rtl/lanesim.f: the cpu (its vendored core first), system and hostlink_regs. The cpu's lint
# configuration switches the vendored core's warnings off for that file only.
LS_RTL := $(addprefix src/rtl/,$(shell cat src/rtl/lanesim.f))
CPU_VLT := src/components/cpu/rtl/cpu_vendor.vlt

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-20s %s\n", $$1, $$2}'
	@echo "  AW=<n> on any target but depth: tiles with n row address bits, 10 to 12 (default 10), under build/aw<n>/"

# ---- The design: acc_checked split over SPLIT tiles by the compiler ---------------------------
SPLIT         ?= 2
SPLITS        := 2 3
SPLIT_INSTR_2 := 20
SPLIT_INSTR_3 := 16
ACC_DIR       := src/components/tile/uvm/designs/acc
ACC_SRCS      := $(ACC_DIR)/acc.v $(ACC_DIR)/acc_checked.v
COMPILER      := $(wildcard src/components/compiler/*.py src/components/compiler/lanesim/*.py)
DBUILD        := $(B)/acc$(SPLIT)

.PHONY: split
split: $(DBUILD)/xchg.hex ## split the accumulator over SPLIT tiles (2 or 3) into build/accSPLIT/ (build/awN/accSPLIT/ with AW=N)

$(DBUILD)/xchg.hex: $(ACC_SRCS) $(COMPILER)
	$(PYTHON) src/components/compiler/lsc.py --top acc_checked --out $(DBUILD) --tiles $(SPLIT) \
	  --tile-instr $(SPLIT_INSTR_$(SPLIT)) $(AW_LSC) $(ACC_SRCS)

# ---- The firmware: src/fw/, for the cpu in lanesim ----------------------------------------------------
# One firmware for every design: the design arrives in the input stream. Built with the cpu's sw/
# (start code, linker script, cpu.h) into one 32-bit word per line, the whole 16 KB RAM from address
# 0. No libgcc: a multiply or divide in the code fails the link. The linker script fails a program
# that leaves less than 512 bytes for the stack.
RV_PREFIX ?= riscv64-unknown-elf-
CPU_SW    := src/components/cpu/sw
FW_SRCS   := src/fw/main.c src/fw/lanesim.c
FW_DEPS   := $(FW_SRCS) src/fw/lanesim.h $(CPU_SW)/cpu_start.S $(CPU_SW)/cpu_link.ld $(CPU_SW)/cpu.h
FW_FLAGS  := -march=rv32i -mabi=ilp32 -O2 -ffreestanding -nostdlib -nostartfiles -mno-relax -Wall -Wextra \
  -Wl,--no-warn-rwx-segments -T $(CPU_SW)/cpu_link.ld -I$(CPU_SW)
FW_HEX    := build/fw/lanesim_fw.hex

.PHONY: fw
fw: $(FW_HEX) ## build the firmware into build/fw/lanesim_fw.hex and print its sizes (needs riscv64-unknown-elf-gcc)

$(FW_HEX): $(FW_DEPS)
	@command -v $(RV_PREFIX)gcc >/dev/null || \
	  (echo "$(RV_PREFIX)gcc not found: see tools/setup_tools.sh for how to install it"; false)
	@mkdir -p build/fw
	$(RV_PREFIX)gcc $(FW_FLAGS) -o build/fw/lanesim_fw.elf $(CPU_SW)/cpu_start.S $(FW_SRCS)
	$(RV_PREFIX)objcopy -O binary --pad-to=0x4000 --gap-fill=0 build/fw/lanesim_fw.elf build/fw/lanesim_fw.bin
	od -An -tx4 -v -w4 build/fw/lanesim_fw.bin > $@
	$(RV_PREFIX)objdump -d build/fw/lanesim_fw.elf > build/fw/lanesim_fw.dis
	@$(RV_PREFIX)size build/fw/lanesim_fw.elf | tee build/fw/size.txt

# ---- UVM, common to every set -------------------------------------------------------------------
VLT_QUIET := -Wno-fatal -Wno-lint -Wno-style
# The +incdir paths stand for the root the SystemVerilog `include lines were written against:
# src/ for "uvm/system/...", src/components/ for "tile/uvm/...", and the hostlink and cluster
# folders for the includes of their own packages.
# -Werror-USERFATAL: a build-time check that fails ($fatal in a generate) stops the build.
UVM_FLAGS := --binary -j $(JOBS) --assert --timing --timescale 1ns/1ps $(VLT_QUIET) -Wno-SYMRSVDWORD \
  -Wno-ZERODLY -Wno-CONSTRAINTIGN -Werror-USERFATAL +define+UVM_NO_DPI +define+LANESIM_UVM $(AW_VLT) +incdir+$(UVM_HOME) \
  +incdir+src +incdir+src/components +incdir+src/components/hostlink +incdir+src/components/cluster

# The components' own assertions stay bound in: tile_sva and cluster_sva in every set, hostlink_sva
# through the hostlink. system_cluster_sva checks the wires between the cluster and its tiles.
SC_SVA := src/components/tile/uvm/sva/tile_sva.sv src/components/cluster/uvm/sva/cluster_sva.sv src/uvm/sva/system_cluster_sva.sv

define need_uvm
	@test -f $(UVM_HOME)/uvm_pkg.sv || \
	  (echo "UVM sources not found at $(UVM_HOME); run tools/setup_tools.sh or set UVM_HOME"; false)
endef

# ---- Tiles + cluster, row level: src/components/cluster/uvm/rows/ on system_cluster with TILES real tiles ------
ROWS_DIR   := $(B)/rows$(TILES)
ROWS_BIN   := $(ROWS_DIR)/uvm/Vtb_system_cluster_rows_top
ROWS_SRCS  := $(SC_RTL) $(SC_SVA) src/components/cluster/uvm/cluster_if.sv src/components/cluster/uvm/cluster_tile_if.sv \
  src/components/tile/uvm/isa/isa_gen_pkg.sv \
  src/components/cluster/uvm/rows/rows_uvm_pkg.sv src/components/cluster/uvm/rows/rows_tests_pkg.sv \
  src/uvm/system_cluster/tb_system_cluster_rows_top.sv
ROWS_DEPS  := $(ROWS_SRCS) $(shell find src/components/cluster/uvm -name "*.sv") src/components/tile/uvm/isa/env/isa_model.sv
ROWS_TESTS := rows_smoke_test rows_random_test rows_host_test rows_length_test rows_xchg_test \
  rows_stall_test rows_error_test rows_missing_test rows_closure_test
ROWS_TEST  ?= rows_smoke_test

define rows_build   # $(1) = output directory, $(2) = extra defines
	$(need_uvm)
	@mkdir -p $(1)
	@echo "verilator: building the row-level UVM testbench on system_cluster ($(TILES) tiles), log in $(1)/build.log"
	@$(VERILATOR) $(UVM_FLAGS) +define+CLUSTER_TILES=$(TILES) $(2) --top-module tb_system_cluster_rows_top \
	  -Mdir $(1) $(UVM_HOME)/uvm_pkg.sv $(ROWS_SRCS) > $(1)/build.log 2>&1 \
	  || (grep -m 20 -A3 '%Error' $(1)/build.log; false)
endef

.PHONY: rows-build rows-sim rows-regress
rows-build: $(ROWS_BIN) ## build the row-level testbench on system_cluster (TILES real tiles)

$(ROWS_BIN): $(ROWS_DEPS)
	$(call rows_build,$(ROWS_DIR)/uvm,)

rows-sim: $(ROWS_BIN) ## run one row-level test on real tiles: make rows-sim ROWS_TEST=rows_stall_test
	@$(PYTHON) tools/regress.py --bin $(ROWS_BIN) --logs $(ROWS_DIR)/logs --seed $(SEED) $(ROWS_TEST)

rows-regress: $(ROWS_BIN) ## tiles + cluster: the 9 row-level tests on TILES real tiles (default 3)
	@echo "row level, system_cluster with $(TILES) tiles:"
	@$(PYTHON) tools/regress.py --bin $(ROWS_BIN) --logs $(ROWS_DIR)/logs --seed $(SEED) $(ROWS_TESTS)

# ---- Tiles + cluster, design level: src/uvm/system_cluster/design/ on system_cluster ---------------
DESIGN_BIN   := $(DBUILD)/design/Vtb_design_top
DESIGN_SRCS  := $(ACC_SRCS) $(DBUILD)/ref_lanes.sv src/components/tile/uvm/tile_if.sv src/components/tile/uvm/design/ref_lanes_if.sv \
  $(SC_SVA) src/components/tile/uvm/sva/acc_sva.sv src/components/cluster/uvm/cluster_if.sv \
  src/uvm/system_cluster/design/design_uvm_pkg.sv src/uvm/system_cluster/design/design_acc_tests_pkg.sv \
  src/uvm/system_cluster/design/tb_design_top.sv
DESIGN_DEPS  := $(SC_RTL) $(filter-out $(DBUILD)/%,$(DESIGN_SRCS)) \
  $(shell find src/uvm/system_cluster/design src/components/tile/uvm/design -name "*.sv")
DESIGN_TESTS := acc_smoke_test acc_random_test acc_mixed_test acc_corner_test acc_reset_test
DESIGN_TEST  ?= acc_mixed_test

define design_build   # $(1) = output directory, $(2) = extra defines
	$(need_uvm)
	@mkdir -p $(1)
	@echo "verilator: building the design-level UVM testbench for acc$(SPLIT) on system_cluster, log in $(1)/build.log"
	@$(VERILATOR) $(UVM_FLAGS) $(2) --top-module tb_design_top -Mdir $(1) $(UVM_HOME)/uvm_pkg.sv \
	  $(firstword $(SC_RTL)) $(DBUILD)/cluster_map_pkg.sv $(filter-out $(firstword $(SC_RTL)),$(SC_RTL)) \
	  $(DESIGN_SRCS) > $(1)/build.log 2>&1 || (grep -m 20 -A3 '%Error' $(1)/build.log; false)
endef

.PHONY: design-build design-sim design-regress design-one fault-demo
design-build: $(DESIGN_BIN) ## build the design-level testbench for SPLIT

$(DESIGN_BIN): $(DBUILD)/xchg.hex $(DESIGN_DEPS)
	$(call design_build,$(DBUILD)/design,)

design-sim: $(DESIGN_BIN) ## run one design-level test: make design-sim SPLIT=3 DESIGN_TEST=acc_random_test
	@$(PYTHON) tools/regress.py --bin $(DESIGN_BIN) --prog $(DBUILD) --logs $(DBUILD)/design-logs \
	  --seed $(SEED) $(DESIGN_TEST)

design-regress: ## tiles + cluster: the 5 design-level tests on both splits (acc2, acc3)
	@for s in $(SPLITS); do \
	  echo "design level, acc split over $$s tiles:"; \
	  $(MAKE) --no-print-directory design-one SPLIT=$$s || exit 1; \
	done

design-one: $(DESIGN_BIN)
	@$(PYTHON) tools/regress.py --bin $(DESIGN_BIN) --prog $(DBUILD) --logs $(DBUILD)/design-logs \
	  --seed $(SEED) $(DESIGN_TESTS)

fault-demo: $(DESIGN_BIN) ## change one exchange entry of the split (SPLIT) and show the scoreboard catch it
	@$(PYTHON) src/uvm/system_cluster/flip_entry.py $(DBUILD) $(DBUILD)_fault
	@$(PYTHON) tools/regress.py --expect-mismatch --bin $(DESIGN_BIN) --prog $(DBUILD)_fault \
	  --logs $(DBUILD)_fault/logs --seed $(SEED) acc_mixed_test

# ---- Through the hostlink: a controller runs the design through the hostlink on system ---------
TB_SRCS := $(DBUILD)/ref_lanes.sv src/components/tile/uvm/tile_if.sv src/components/tile/uvm/design/ref_lanes_if.sv \
  src/components/hostlink/uvm/hostlink_if.sv src/uvm/system/system_probe_if.sv src/components/hostlink/uvm/sva/hostlink_sva.sv $(SC_SVA) \
  src/components/tile/uvm/sva/acc_sva.sv src/uvm/sva/system_sva.sv \
  src/components/hostlink/uvm/hostlink/hostlink_uvm_pkg.sv src/uvm/system/system_uvm_pkg.sv \
  src/uvm/system/system_tests_pkg.sv src/uvm/system/tb_system_top.sv
TB_DEPS := $(shell find src/uvm/system src/uvm/sva src/components/hostlink/uvm src/components/tile/uvm/design -name "*.sv") $(SC_SVA) \
  src/uvm/system_cluster/design/agent/design_xchg_word.sv
UVM_BIN := $(DBUILD)/uvm/Vtb_system_top
TESTS   := sys_smoke_test sys_random_test sys_ratio_test sys_slow_host_test sys_run_test \
  sys_reset_test sys_error_test sys_tile_error_test sys_neighbour_test sys_closure_test
TEST    ?= sys_smoke_test

define uvm_build   # $(1) = output directory, $(2) = extra defines
	$(need_uvm)
	@mkdir -p $(1)
	@echo "verilator: building the UVM testbench through the hostlink for acc$(SPLIT), log in $(1)/build.log"
	@$(VERILATOR) $(UVM_FLAGS) $(2) --top-module tb_system_top -Mdir $(1) $(UVM_HOME)/uvm_pkg.sv \
	  $(firstword $(RTL)) $(DBUILD)/cluster_map_pkg.sv $(filter-out $(firstword $(RTL)),$(RTL)) $(ACC_SRCS) \
	  $(TB_SRCS) > $(1)/build.log 2>&1 || (grep -m 20 -A3 '%Error' $(1)/build.log; false)
endef

.PHONY: uvm-build sim sys-regress regress-one regress
uvm-build: $(UVM_BIN) ## build the testbench through the hostlink for SPLIT

$(UVM_BIN): $(DBUILD)/xchg.hex $(RTL) $(TB_DEPS)
	$(call uvm_build,$(DBUILD)/uvm,)

sim: $(UVM_BIN) ## run one test through the hostlink: make sim TEST=sys_ratio_test SPLIT=3 SEED=7
	@$(PYTHON) tools/regress.py --bin $(UVM_BIN) --prog $(DBUILD) --logs $(DBUILD)/logs \
	  --seed $(SEED) $(TEST)

sys-regress: ## through the hostlink: the 10 sys tests on both splits (acc2, acc3)
	@for s in $(SPLITS); do \
	  echo "through the hostlink, acc split over $$s tiles:"; \
	  $(MAKE) --no-print-directory regress-one SPLIT=$$s || exit 1; \
	done

regress-one: $(UVM_BIN)
	@$(PYTHON) tools/regress.py --bin $(UVM_BIN) --prog $(DBUILD) --logs $(DBUILD)/logs \
	  --seed $(SEED) $(TESTS)

regress: ## all four sets in order: rows-regress, design-regress, sys-regress, ls-regress
	@$(MAKE) --no-print-directory rows-regress
	@$(MAKE) --no-print-directory design-regress
	@$(MAKE) --no-print-directory sys-regress
	@$(MAKE) --no-print-directory ls-regress

# ---- The machine: src/uvm/lanesim/ on lanesim with the firmware, judged against the RTL -------
# One build per design, because the reference (the design's RTL, ref_lanes.sv) is compiled in:
# acc2 (acc_checked over 2 tiles), acc3 (over 3), accbug2 (acc_checked around acc_bug, over 2) and
# mac4 (the compiler's mac12, a 12-bit multiply-accumulate, over 4 tiles); at AW 12 also mac12x6
# (6 copies of mac12 side by side, over 2 tiles). Each under build/ls_<LS_DESIGN>/. The images
# are the compiler's image.hex of each.
LS_DESIGN  ?= acc2
LS_DESIGNS := acc2 acc3 accbug2 mac4
# mac12x6 needs tiles of 4,096 rows: on 2 tiles of 1,024 or 2,048 it does not fit.
ifeq ($(AW),12)
  LS_DESIGNS += mac12x6
endif
LS_TILES_acc2    := 2
LS_TILES_acc3    := 3
LS_TILES_accbug2 := 2
LS_TILES_mac4    := 4
LS_TILES_mac12x6 := 2
ACCBUG_DIR := src/components/tile/uvm/designs/acc_bug
MAC_DIR    := src/components/compiler/tests/designs/mac
LS_DSRC_acc2     := $(ACC_SRCS)
LS_DSRC_acc3     := $(ACC_SRCS)
LS_DSRC_accbug2  := $(ACCBUG_DIR)/acc.v $(ACC_DIR)/acc_checked.v
LS_DSRC_mac4     := $(MAC_DIR)/mac.v $(MAC_DIR)/mac12.v
LS_DSRC_mac12x6  := $(MAC_DIR)/mac.v $(MAC_DIR)/mac12x6.v
# mac12 over 4 tiles: no --tile-instr spreads it over 4 (the logic of acc[27] alone needs 419
# instructions, and from 419 up the split takes at most 3 tiles); --tile-rows 566 to 581 does.
# 570: 378, 401, 411 and 419 instructions, 64 exchange entries (src/uvm/README.md, Requirements).
MAC4_SPLIT := --tiles 4 --tile-rows 570
# mac12x6 over 2 tiles with nothing forced: the compiler fills tile 0's rows, past 2,048, and puts
# the rest on tile 1.
MAC12X6_SPLIT := --tiles 2
LS_TILES   := $(LS_TILES_$(LS_DESIGN))
LS_DIR     := $(B)/ls_$(LS_DESIGN)
LS_BIN     := $(LS_DIR)/uvm/Vtb_lanesim_top
LS_SVA     := src/uvm/sva/lanesim_sva.sv src/components/cpu/uvm/sva/cpu_sva.sv src/components/hostlink/uvm/sva/hostlink_regs_sva.sv \
  src/components/hostlink/uvm/sva/hostlink_sva.sv src/uvm/sva/system_sva.sv $(SC_SVA)
LS_SRCS    := $(CPU_VLT) $(LS_RTL) $(LS_SVA) src/components/cpu/uvm/cpu_if.sv src/components/hostlink/uvm/hostlink_if.sv \
  src/uvm/lanesim/lanesim_if.sv src/uvm/lanesim/lanesim_probe_if.sv src/uvm/lanesim/lanesim_ref_if.sv \
  src/components/cpu/uvm/cpu/cpu_uvm_pkg.sv \
  src/components/hostlink/uvm/hostlink/hostlink_uvm_pkg.sv src/uvm/lanesim/lanesim_uvm_pkg.sv \
  src/uvm/lanesim/lanesim_tests_pkg.sv src/uvm/lanesim/tb_lanesim_top.sv
LS_DEPS    := $(LS_SRCS) $(shell find src/uvm/lanesim src/components/cpu/uvm/cpu src/components/hostlink/uvm/hostlink -name "*.sv")
# The images every machine test may stream (ls_image_test takes the other tile count's); a
# design's own image is a prerequisite of its build.
LS_IMAGES  := $(foreach d,acc2 acc3 accbug2 mac4,$(B)/$(d)/image.hex)
LS_TESTS_acc2    := ls_smoke_test ls_run_test ls_long_test ls_again_test ls_image_test ls_sizes_test ls_reset_test \
  ls_ratio_test ls_closure_test ls_fault_test ls_tile_error_test ls_mirror_test
LS_TESTS_acc3    := ls_smoke_test ls_run_test ls_long_test ls_image_test ls_sizes_test ls_tile_error_test
LS_TESTS_accbug2 := ls_design_bug_test ls_closure_test
LS_TESTS_mac4    := ls_smoke_test ls_run_test ls_long_test ls_tile_error_test
LS_TESTS_mac12x6 := ls_smoke_test ls_run_test ls_long_test
# ls_fault_test runs a program of one illegal instruction in place of the firmware, ls_mirror_test
# one that uses hostlink_regs' registers at mirrored addresses (src/uvm/lanesim/ls_mirror.S).
LS_FAULT_HEX  := build/fw/ls_fault.hex
LS_MIRROR_HEX := build/fw/ls_mirror.hex
LS_FW_TESTS   := $(LS_FAULT_HEX) $(LS_MIRROR_HEX)
LS_ARGS       := --test-args ls_fault_test=+FW=$(LS_FAULT_HEX) --test-args ls_mirror_test=+FW=$(LS_MIRROR_HEX)
# mac4: the cpu streams 5,190 words and sends 132 commands per step, so a run needs more than the
# default 400,000 host clocks. In make regress ls_run_test and ls_long_test run fewer steps
# (+STEPS), and ls_tile_error_test only tile 3 (the tile no other design has), to keep make check's
# default level within its time; ls-long runs them at full length, all 4 tiles, in the full level
# (tools/run_checks.py, step main-ls-long).
LS_CLOCKS_mac4 := $(foreach t,$(LS_TESTS_mac4),--test-args $(t)=+MAX_CLOCKS=4000000)
LS_ARGS_mac4   := $(LS_CLOCKS_mac4) --test-args ls_run_test=+STEPS=16 --test-args ls_long_test=+STEPS=3 \
                  --test-args ls_tile_error_test=+ERR_FIRST_TILE=3
# At another AW the images are under build/aw<n>/: every machine test gets +IMG_DIR.
LS_ALL_TESTS := $(sort $(LS_TESTS_acc2) $(LS_TESTS_acc3) $(LS_TESTS_accbug2) $(LS_TESTS_mac4))
LS_IMG_ARG   := $(if $(AW_VLT),+IMG_DIR=$(B))
LS_AW_ARGS   := $(foreach t,$(if $(AW_VLT),$(LS_ALL_TESTS)),--test-args $(t)=$(LS_IMG_ARG))
# mac12x6 as mac4: a 9,928-word image and 341 commands per step need more than 400,000 host
# clocks; ls_run_test and ls_long_test run 16 and 3 steps.
LS_ARGS_mac12x6 := $(foreach t,$(LS_TESTS_mac12x6),--test-args $(t)=+MAX_CLOCKS=4000000) \
                   --test-args ls_run_test=+STEPS=16 --test-args ls_long_test=+STEPS=3
LS_ARGS_D  = $(LS_ARGS) $(LS_ARGS_$(LS_DESIGN)) $(LS_AW_ARGS)
LS_TESTS   = $(LS_TESTS_$(LS_DESIGN))
LS_TEST    ?= ls_smoke_test

# $(1) = output directory, $(2) = extra defines. The design's map and its 64-lane reference come
# from the compiler; -Werror-USERFATAL makes ref_lanes.sv's check of the flip-flop names stop the
# build (src/components/compiler/README.md, Flip-flops by name).
define ls_build
	$(need_uvm)
	@mkdir -p $(1)
	@echo "verilator: building the UVM testbench of lanesim for $(LS_DESIGN) ($(LS_TILES) tiles), log in $(1)/build.log"
	@$(VERILATOR) $(UVM_FLAGS) -Werror-USERFATAL +incdir+src/components/cpu +define+LANESIM_TILES=$(LS_TILES) \
	  +define+LANESIM_DESIGN=\"$(LS_DESIGN)\" $(2) --top-module tb_lanesim_top -Mdir $(1) $(UVM_HOME)/uvm_pkg.sv \
	  $(B)/$(LS_DESIGN)/cluster_map_pkg.sv $(LS_SRCS) $(LS_DSRC_$(LS_DESIGN)) $(B)/$(LS_DESIGN)/ref_lanes.sv \
	  > $(1)/build.log 2>&1 || (grep -m 20 -A3 '%Error' $(1)/build.log; false)
endef

.PHONY: ls-images ls-build ls-sim ls-regress ls-one ls-long ls-mutants mutant-ls
ls-images: $(foreach d,$(LS_DESIGNS),$(B)/$(d)/image.hex) ## the images the machine's tests stream: acc2, acc3, accbug2 (acc_bug over 2 tiles), mac4; mac12x6 at AW 12

$(B)/acc2/image.hex $(B)/acc3/image.hex: $(B)/acc%/image.hex: $(ACC_SRCS) $(COMPILER)
	@$(MAKE) --no-print-directory split SPLIT=$*

$(LS_FW_TESTS): build/fw/%.hex: src/uvm/lanesim/%.S $(CPU_SW)/cpu_start.S $(CPU_SW)/cpu_link.ld
	@mkdir -p build/fw
	$(RV_PREFIX)gcc $(FW_FLAGS) -o build/fw/$*.elf $(CPU_SW)/cpu_start.S src/uvm/lanesim/$*.S
	$(RV_PREFIX)objcopy -O binary --pad-to=0x4000 --gap-fill=0 build/fw/$*.elf build/fw/$*.bin
	od -An -tx4 -v -w4 build/fw/$*.bin > $@

$(B)/accbug2/image.hex: $(ACCBUG_DIR)/acc.v $(ACC_DIR)/acc_checked.v $(COMPILER)
	$(PYTHON) src/components/compiler/lsc.py --top acc_checked --out $(B)/accbug2 --tiles 2 \
	  --tile-instr $(SPLIT_INSTR_2) $(AW_LSC) $(ACCBUG_DIR)/acc.v $(ACC_DIR)/acc_checked.v

$(B)/mac4/image.hex: $(LS_DSRC_mac4) $(COMPILER)
	$(PYTHON) src/components/compiler/lsc.py --top mac12 --out $(B)/mac4 $(MAC4_SPLIT) $(AW_LSC) $(LS_DSRC_mac4)

$(B)/mac12x6/image.hex: $(LS_DSRC_mac12x6) $(COMPILER)
	$(PYTHON) src/components/compiler/lsc.py --top mac12x6 --out $(B)/mac12x6 $(MAC12X6_SPLIT) $(AW_LSC) \
	  $(LS_DSRC_mac12x6)

ls-build: $(LS_BIN) ## build the machine's testbench for LS_DESIGN (acc2, acc3, accbug2, mac4, mac12x6 at AW 12; default acc2)

$(LS_BIN): $(LS_DEPS) $(LS_RTL) $(B)/$(LS_DESIGN)/image.hex
	$(call ls_build,$(LS_DIR)/uvm,)

ls-sim: $(LS_BIN) $(FW_HEX) $(LS_FW_TESTS) $(LS_IMAGES) ## run one test of the machine: make ls-sim LS_DESIGN=acc3 LS_TEST=ls_run_test SEED=3
	@$(PYTHON) tools/regress.py --bin $(LS_BIN) --logs $(LS_DIR)/logs --seed $(SEED) $(LS_ARGS_D) $(LS_TEST)

ls-regress: ## the machine: its tests on acc2, acc3, accbug2 and mac4 (and mac12x6 at AW 12), one build each
	@for d in $(LS_DESIGNS); do \
	  $(MAKE) --no-print-directory ls-one LS_DESIGN=$$d || exit 1; \
	done

ls-one: $(LS_BIN) $(FW_HEX) $(LS_FW_TESTS) $(LS_IMAGES)
	@echo "the machine, $(LS_DESIGN) on lanesim with $(LS_TILES) tiles:"
	@$(PYTHON) tools/regress.py --bin $(LS_BIN) --logs $(LS_DIR)/logs --seed $(SEED) $(LS_ARGS_D) $(LS_TESTS)

ls-long: $(FW_HEX) ## mac4's tests at full length (ls_run_test 64 steps, ls_long_test 12); a step of make check-full
	@$(MAKE) --no-print-directory ls-build LS_DESIGN=mac4
	@echo "the machine, mac4 on lanesim with 4 tiles, full length:"
	@$(PYTHON) tools/regress.py --bin $(B)/ls_mac4/uvm/Vtb_lanesim_top --logs $(B)/ls_mac4/logs-long --seed $(SEED) \
	  $(LS_CLOCKS_mac4) $(LS_AW_ARGS) $(LS_TESTS_mac4)

# The planted problems of the machine (src/uvm/README.md, Machine, Planted problems).
# ls-mutants: each of the 10 wiring bugs of system_pkg, one build each on acc2; each listed test must
# show mismatches. Bit 7 (in_valid tied high) shows only when the cpu reads during a gap of the
# stream, so only the tests with long gaps are listed for it. Bit 6 (bus_addr[4] tied low) also
# runs ls_mirror_test, which uses the same registers. Bit 9 (tile 0's error tied low) shows
# only when a tile raises error, so only ls_tile_error_test is listed for it. Then bits 0 (tile
# numbers 1 and 2 swapped: on 4 tiles both exist), 3 (row read data of tiles 0 and 1 swapped: the
# exchange's reads) and 4 (tile 0's first flip-flop row for every tile) on mac4, against mac4's
# tests. Each build is deleted after its run, caught or not; the logs stay.
LS_MUTANTS ?= 0000000001 0000000010 0000000100 0000001000 0000010000 0000100000 0001000000 0010000000 0100000000 \
  1000000000
LS_MUTANTS_mac4 ?= 0000000001 0000001000 0000010000
LS_MUT_DIR := $(B)/ls_$(LS_DESIGN)_mut_$(MUT_MASK)
LS_MUT_ALL := ls_smoke_test ls_run_test ls_long_test ls_again_test ls_image_test ls_reset_test ls_ratio_test
LS_MUT_TESTS_0001000000 := $(LS_MUT_ALL) ls_mirror_test
LS_MUT_TESTS_0010000000 := ls_run_test ls_again_test
LS_MUT_TESTS_1000000000 := ls_tile_error_test
LS_MUT_TESTS_mac4 := $(LS_TESTS_mac4)
LS_MUT_TESTS = $(or $(LS_MUT_TESTS_$(LS_DESIGN)),$(LS_MUT_TESTS_$(MUT_MASK)),$(LS_MUT_ALL))

.PHONY: ls-fault-image ls-design-bug
ls-mutants: ## the 10 planted wiring bugs, each against the machine's tests on acc2; bits 0, 3 and 4 on mac4
	@for m in $(LS_MUTANTS); do \
	  $(MAKE) --no-print-directory mutant-ls MUT_MASK=$$m LS_DESIGN=acc2 || exit 1; \
	done
	@for m in $(LS_MUTANTS_mac4); do \
	  $(MAKE) --no-print-directory mutant-ls MUT_MASK=$$m LS_DESIGN=mac4 || exit 1; \
	done

mutant-ls: $(FW_HEX) $(LS_FW_TESTS) $(LS_IMAGES)
	@echo "planted bug mask $(MUT_MASK), lanesim, $(LS_DESIGN):"
	$(call ls_build,$(LS_MUT_DIR)/uvm,"+define+LANESIM_BUGS=10'b$(MUT_MASK)")
	@$(PYTHON) tools/regress.py --expect-mismatch --bin $(LS_MUT_DIR)/uvm/Vtb_lanesim_top \
	  --logs $(LS_MUT_DIR)/logs --seed $(SEED) $(LS_ARGS_D) $(LS_MUT_TESTS); r=$$?; rm -rf $(LS_MUT_DIR)/uvm; exit $$r

# The compiler's output changed: entry 0 of acc2's exchange table with bit 0 flipped, in image.hex
# too, with its sum made right again. The machine runs it; the reference does not care.
ls-fault-image: $(FW_HEX) $(LS_IMAGES) ## acc2's image with one exchange entry changed; K0 to K5 must show it
	@$(MAKE) --no-print-directory ls-build LS_DESIGN=acc2
	@$(PYTHON) src/uvm/system_cluster/flip_entry.py $(B)/acc2 $(B)/ls_fault_image/acc2 --image
	@echo "acc2's image with one exchange entry changed, lanesim:"
	@$(PYTHON) tools/regress.py --expect-mismatch --bin $(B)/ls_acc2/uvm/Vtb_lanesim_top \
	  --logs $(B)/ls_fault_image/logs --seed $(SEED) \
	  --test-args ls_smoke_test=+IMG_DIR=$(B)/ls_fault_image --test-args ls_run_test=+IMG_DIR=$(B)/ls_fault_image \
	  ls_smoke_test ls_run_test

# The input design wrong (question 2): no mismatch with the reference, and its checks fire.
ls-design-bug: $(FW_HEX) $(LS_IMAGES) ## accbug2: 0 mismatches against the reference, the design's checks fire
	@$(MAKE) --no-print-directory ls-build LS_DESIGN=accbug2
	@echo "accbug2, a bug in the input design, lanesim:"
	@$(PYTHON) tools/regress.py --expect-bug --bin $(B)/ls_accbug2/uvm/Vtb_lanesim_top \
	  --logs $(B)/ls_accbug2/bug-logs --seed $(SEED) $(LS_AW_ARGS) ls_design_bug_test

# ---- Code coverage of the top-level RTL: lines and toggles ------------------------------------
# The top level closes its own files only, src/rtl/*.sv (src/uvm/README.md, Code coverage). Every
# level whose build compiles them runs here with Verilator's line and toggle coverage, in builds of
# its own under build/cov/ (coverage slows the simulation, so the normal builds stay without it):
#   rows<T>      the row level on system_cluster with T real tiles (COV_ROWS_TILES: 3, as in
#                rows-regress, and 4, so tile 3 is driven at the row level too)
#   design_acc<S> the design level on acc2 and acc3
#   sys_acc<S>   the system level on acc2 and acc3
#   ls_<D>       the machine on acc2, acc3, accbug2 and mac4
# Each test runs once on SEED and writes one data file, <build>/data/<test>_s<seed>.dat; the
# tests are those of make regress, plus the COV_ARGS_* and COV_*_EXTRA below. tools/coverage.py
# merges every data file. The other components' files are shown apart as "closed in its
# component" (each closes its own in its folder) and the PicoRV32 core as vendored. Every point
# of src/rtl/ must be hit or listed with its reason in src/uvm/coverage_exclude.txt: a point that
# is neither (build/cov/holes.txt), a stale exclusion, or a failed build or test fails the target.
# The builds stay for the next seed (about 1 GB each).
COV_FLAGS := --coverage-line --coverage-toggle
COV_DIR   := $(B)/cov
COV_ROWS  := $(COV_DIR)/rows$(TILES)
COV_DES   := $(COV_DIR)/design_acc$(SPLIT)
COV_SYS   := $(COV_DIR)/sys_acc$(SPLIT)
COV_LS    := $(COV_DIR)/ls_$(LS_DESIGN)
COV_ROWS_TILES := 3 4
# rows_count_test (the cluster's C8, not in rows-regress): 65,540 runs, so bits 0 to 15 of the
# cluster's and every tile's cycles rise and fall. On 4 tiles only: they include 3.
COV_ROWS_EXTRA_4 := rows_count_test
COV_ROWS_TESTS = $(ROWS_TESTS) $(COV_ROWS_EXTRA_$(TILES))
# sys_closure_test on acc2: one RUN of 32,768 cycles (+LONG_RUN) in place of 8,192, so bits 0
# to 15 of system's cycles rise and fall.
COV_ARGS_SYS_2 := --test-args sys_closure_test=+LONG_RUN=32768
# Verilator 5.055 rejects a function call in a sensitivity list (`@(posedge vif().clk)` in the
# cpu's testbench) once line coverage puts a counter in the function. So the coverage builds
# switch coverage off for the testbench and UVM files (tb_off.vlt); the RTL keeps it.
# $(1) = folder
cov_vlt    = mkdir -p $(1) && printf '`verilator_config\ncoverage_off -file "*uvm/*"\ncoverage_off -file "$(UVM_HOME)/*"\n' > $(1)/tb_off.vlt
# $(1) = folder, $(2) = tests: one data file per test and seed, <folder>/data/<test>_s<seed>.dat
cov_args   = $(foreach t,$(2),--test-args $(t)=+verilator+coverage+file+$(1)/data/$(t)_s{seed}.dat)

.PHONY: coverage cov-rows cov-design cov-sys cov-ls cov-merge
coverage: ## line and toggle coverage of src/rtl/: every level on every build, merged, strict (build/cov/)
	@for t in $(COV_ROWS_TILES); do $(MAKE) --no-print-directory cov-rows TILES=$$t || exit 1; done
	@for s in $(SPLITS); do $(MAKE) --no-print-directory cov-design SPLIT=$$s || exit 1; done
	@for s in $(SPLITS); do $(MAKE) --no-print-directory cov-sys SPLIT=$$s || exit 1; done
	@for d in $(LS_DESIGNS); do $(MAKE) --no-print-directory cov-ls LS_DESIGN=$$d || exit 1; done
	@$(MAKE) --no-print-directory cov-merge

cov-merge: ## merge every data file in build/cov/*/data/ into the table of src/rtl/ (strict)
	@$(PYTHON) tools/coverage.py --flist src/rtl/lanesim.f --vendored '*vendor/*' --component 'src/components/*' \
	  --exclude src/uvm/coverage_exclude.txt --strict --out $(COV_DIR) \
	  --title "top level: rows on 3 and 4 tiles, design and sys on acc2 and acc3, ls on $(LS_DESIGNS), SEED=$(SEED)" \
	  $(sort $(wildcard $(COV_DIR)/*/data/*.dat))

cov-rows: $(COV_ROWS)/uvm/Vtb_system_cluster_rows_top
	@rm -rf $(COV_ROWS)/data && mkdir -p $(COV_ROWS)/data
	@echo "row level, system_cluster with $(TILES) tiles, coverage build:"
	@$(PYTHON) tools/regress.py --bin $(COV_ROWS)/uvm/Vtb_system_cluster_rows_top --logs $(COV_ROWS)/logs \
	  --seed $(SEED) $(call cov_args,$(COV_ROWS),$(COV_ROWS_TESTS)) $(COV_ROWS_TESTS)

$(COV_ROWS)/uvm/Vtb_system_cluster_rows_top: $(ROWS_DEPS)
	@$(call cov_vlt,$(COV_ROWS))
	$(call rows_build,$(COV_ROWS)/uvm,$(COV_FLAGS) $(COV_ROWS)/tb_off.vlt)

cov-design: $(COV_DES)/design/Vtb_design_top
	@rm -rf $(COV_DES)/data && mkdir -p $(COV_DES)/data
	@echo "design level, acc$(SPLIT) on system_cluster, coverage build:"
	@$(PYTHON) tools/regress.py --bin $(COV_DES)/design/Vtb_design_top --prog $(DBUILD) --logs $(COV_DES)/logs \
	  --seed $(SEED) $(call cov_args,$(COV_DES),$(DESIGN_TESTS)) $(DESIGN_TESTS)

$(COV_DES)/design/Vtb_design_top: $(DBUILD)/xchg.hex $(DESIGN_DEPS)
	@$(call cov_vlt,$(COV_DES))
	$(call design_build,$(COV_DES)/design,$(COV_FLAGS) $(COV_DES)/tb_off.vlt)

cov-sys: $(COV_SYS)/uvm/Vtb_system_top
	@rm -rf $(COV_SYS)/data && mkdir -p $(COV_SYS)/data
	@echo "through the hostlink, acc$(SPLIT), coverage build:"
	@$(PYTHON) tools/regress.py --bin $(COV_SYS)/uvm/Vtb_system_top --prog $(DBUILD) --logs $(COV_SYS)/logs \
	  --seed $(SEED) $(COV_ARGS_SYS_$(SPLIT)) $(call cov_args,$(COV_SYS),$(TESTS)) $(TESTS)

$(COV_SYS)/uvm/Vtb_system_top: $(DBUILD)/xchg.hex $(RTL) $(TB_DEPS)
	@$(call cov_vlt,$(COV_SYS))
	$(call uvm_build,$(COV_SYS)/uvm,$(COV_FLAGS) $(COV_SYS)/tb_off.vlt)

cov-ls: $(COV_LS)/uvm/Vtb_lanesim_top $(FW_HEX) $(LS_FW_TESTS) $(LS_IMAGES)
	@rm -rf $(COV_LS)/data && mkdir -p $(COV_LS)/data
	@echo "the machine, $(LS_DESIGN) on lanesim with $(LS_TILES) tiles, coverage build:"
	@$(PYTHON) tools/regress.py --bin $(COV_LS)/uvm/Vtb_lanesim_top --logs $(COV_LS)/logs --seed $(SEED) \
	  $(LS_ARGS_D) $(call cov_args,$(COV_LS),$(LS_TESTS)) $(LS_TESTS)

$(COV_LS)/uvm/Vtb_lanesim_top: $(LS_DEPS) $(LS_RTL) $(B)/$(LS_DESIGN)/image.hex
	@$(call cov_vlt,$(COV_LS))
	$(call ls_build,$(COV_LS)/uvm,$(COV_FLAGS) $(COV_LS)/tb_off.vlt)

# ---- Measurements -----------------------------------------------------------------------------
# Per split: acc_random_test driven directly on system_cluster (the driver's clock count), then
# sys_perf_test through the hostlink at host:cluster clock periods (ns) 10:10 and 30:10.
PERF_CLOCKS ?= 10:10 30:10

.PHONY: perf perf-one
perf: ## clocks per simulated cycle, 2 and 3 tiles: driven directly, through the hostlink, then on the machine (and mac4)
	@for s in $(SPLITS); do $(MAKE) --no-print-directory perf-one SPLIT=$$s || exit 1; done
	@for d in acc2 acc3 mac4; do $(MAKE) --no-print-directory ls-perf LS_DESIGN=$$d || exit 1; done

# The machine, its cpu as the controller: ls_perf_test, host and cluster clock 10 ns. A run may take
# up to 4,000,000 host clocks (mac4 needs more than the default 400,000).
.PHONY: ls-perf
ls-perf: $(LS_BIN) $(FW_HEX) $(LS_IMAGES)
	@mkdir -p $(LS_DIR)/perf
	@log=$(LS_DIR)/perf/ls_perf.log; \
	  $(LS_BIN) +UVM_TESTNAME=ls_perf_test +SEED=$(SEED) +verilator+seed+$(SEED) +HOST_NS=10 +CLUSTER_NS=10 \
	    +PHASE_NS=0 +MAX_CLOCKS=4000000 $(LS_IMG_ARG) > $$log 2>&1; \
	  echo "$(LS_DESIGN), lanesim, the cpu as the controller (ls_perf_test), host and cluster clock 10 ns:"; \
	  grep -h 'UVM_INFO.*\[PERF\] ' $$log | sed -e 's/^UVM_INFO.*\[PERF\] /  /'; \
	  $(PYTHON) tools/regress.py --check-log $$log || { echo "  errors, see $$log"; exit 1; }

perf-one: $(DESIGN_BIN) $(UVM_BIN)
	@mkdir -p $(DBUILD)/perf
	@log=$(DBUILD)/perf/direct.log; \
	  $(DESIGN_BIN) +UVM_TESTNAME=acc_random_test +SEED=$(SEED) +verilator+seed+$(SEED) +PROG=$(DBUILD) \
	    > $$log 2>&1; \
	  echo "acc$(SPLIT), driven directly on system_cluster (acc_random_test):"; \
	  grep -h 'tile clocks per simulated cycle' $$log | sed -e 's/^.*tile clocks per simulated cycle: /  clocks per simulated cycle: /'; \
	  $(PYTHON) tools/regress.py --check-log $$log || { echo "  errors, see $$log"; exit 1; }
	@for c in $(PERF_CLOCKS); do \
	  h=$${c%%:*}; k=$${c##*:}; log=$(DBUILD)/perf/perf_$$h-$$k.log; \
	  $(UVM_BIN) +UVM_TESTNAME=sys_perf_test +SEED=$(SEED) +verilator+seed+$(SEED) +PROG=$(DBUILD) \
	    +HOST_NS=$$h +CLUSTER_NS=$$k > $$log 2>&1; \
	  echo "acc$(SPLIT), through the hostlink, host clock $$h ns, cluster clock $$k ns:"; \
	  grep -h 'UVM_INFO.*\[PERF\] ' $$log | sed -e 's/^UVM_INFO.*\[PERF\] /  /'; \
	  $(PYTHON) tools/regress.py --check-log $$log || { echo "  errors, see $$log"; exit 1; }; \
	done

# ---- Planted wiring bugs (BUG_* in src/rtl/system_pkg.sv): one build each, the tests must catch each --
# Bits 0 to 2 (hostlink to cluster) run through the hostlink on acc2. Bits 3 and 4 (cluster to
# tiles) run at the tiles + cluster level: row level on TILES tiles, design level on acc2. Bit 9
# (cluster to tiles: tile 0's error) runs through the hostlink on acc2, against the test that makes
# a real tile raise error (MUT_TESTS_<mask>: a mask's own tests).
# Each build (about 1 GB) is deleted after its run, caught or not; the logs stay.
SYS_MUTANTS ?= 0000000001 0000000010 0000000100 1000000000
SC_MUTANTS  ?= 0000001000 0000010000
MUT_TESTS   ?= sys_random_test sys_run_test sys_neighbour_test
MUT_TESTS_1000000000 := sys_tile_error_test
MUT_ROWS    ?= rows_random_test rows_stall_test
MUT_DESIGN  ?= acc_random_test

.PHONY: mutants mutant-sys mutant-sc
mutants: ## the 10 planted wiring bugs at their levels, a changed exchange entry; then the machine's planted problems
	@for m in $(SYS_MUTANTS); do \
	  $(MAKE) --no-print-directory mutant-sys MUT_MASK=$$m SPLIT=2 || exit 1; \
	done
	@for m in $(SC_MUTANTS); do \
	  $(MAKE) --no-print-directory mutant-sc MUT_MASK=$$m SPLIT=2 || exit 1; \
	done
	@for s in $(SPLITS); do \
	  echo "changed exchange entry, acc split over $$s tiles:"; \
	  $(MAKE) --no-print-directory fault-demo SPLIT=$$s || exit 1; \
	done
	@$(MAKE) --no-print-directory ls-mutants
	@$(MAKE) --no-print-directory ls-fault-image
	@$(MAKE) --no-print-directory ls-design-bug

MUT_DIR := $(DBUILD)/mut_$(MUT_MASK)

mutant-sys: $(DBUILD)/xchg.hex
	@echo "planted bug mask $(MUT_MASK), through the hostlink:"
	$(call uvm_build,$(MUT_DIR)/uvm,"+define+SYSTEM_BUGS=10'b$(MUT_MASK)")
	@$(PYTHON) tools/regress.py --expect-mismatch --bin $(MUT_DIR)/uvm/Vtb_system_top --prog $(DBUILD) \
	  --logs $(MUT_DIR)/logs --seed $(SEED) $(or $(MUT_TESTS_$(MUT_MASK)),$(MUT_TESTS)); r=$$?; rm -rf $(MUT_DIR)/uvm; exit $$r

mutant-sc: $(DBUILD)/xchg.hex
	@echo "planted bug mask $(MUT_MASK), tiles + cluster:"
	$(call rows_build,$(ROWS_DIR)_mut_$(MUT_MASK)/uvm,"+define+SYSTEM_BUGS=10'b$(MUT_MASK)")
	@$(PYTHON) tools/regress.py --expect-mismatch --bin $(ROWS_DIR)_mut_$(MUT_MASK)/uvm/Vtb_system_cluster_rows_top \
	  --logs $(ROWS_DIR)_mut_$(MUT_MASK)/logs --seed $(SEED) $(MUT_ROWS); r=$$?; rm -rf $(ROWS_DIR)_mut_$(MUT_MASK)/uvm; exit $$r
	$(call design_build,$(MUT_DIR)/design,"+define+SYSTEM_BUGS=10'b$(MUT_MASK)")
	@$(PYTHON) tools/regress.py --expect-mismatch --bin $(MUT_DIR)/design/Vtb_design_top --prog $(DBUILD) \
	  --logs $(MUT_DIR)/design-logs --seed $(SEED) $(MUT_DESIGN); r=$$?; rm -rf $(MUT_DIR)/design; exit $$r

# ---- Every check, one table (tools/run_checks.py) ------------------------------------------------
# JOBS and SEED are passed on only if given on the command line or in the environment (the script's
# default for JOBS is 2). More options: make check ARGS="--only cluster --keep-going".
RUN_CHECKS = $(PYTHON) tools/run_checks.py \
  $(if $(filter command line environment,$(origin JOBS)),--jobs $(JOBS)) \
  $(if $(filter command line environment,$(origin SEED)),--seed $(SEED)) $(ARGS)

.PHONY: check-quick check check-full
check-quick: ## every lint, tools/check_repo.py and the compiler's pytest, one table
	@$(RUN_CHECKS) --level quick

check: ## quick, plus every regress target of every component and of the main directory
	@$(RUN_CHECKS) --level default

check-full: ## default, plus every planted-bug target and perf, synth, depth, fmax (hours)
	@$(RUN_CHECKS) --level full

# ---- Static checks, logic depth, place and route ---------------------------------------------------
.PHONY: lint depth fmax fmax-system fmax-system-cluster
LINT_AW := $(VERILATOR) --lint-only -Wall -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM
LINT    := $(LINT_AW) $(AW_VLT)

lint: ## Verilator lint of lanesim, system and system_cluster with 1, 2, 3 and 16 tiles, and with each planted bug
	@for t in 1 2 3 16; do \
	  $(LINT) -GTILES=$$t --top-module lanesim $(CPU_VLT) $(LS_RTL) || exit 1; \
	  $(LINT) -GTILES=$$t --top-module system $(RTL) || exit 1; \
	  $(LINT) -GTILES=$$t --top-module system_cluster $(SC_RTL) || exit 1; \
	done
	@for b in 0000100000 0001000000 0010000000 0100000000; do \
	  $(LINT) "-GBUGS=10'b$$b" --top-module lanesim $(CPU_VLT) $(LS_RTL) || exit 1; \
	done
	@for b in 0000000001 0000000010 0000000100 0000001000 0000010000 1000000000; do \
	  $(LINT) "-GBUGS=10'b$$b" --top-module system $(RTL) || exit 1; \
	done
	@for t in 1 2; do for b in 0000001000 0000010000 1000000000; do \
	  $(LINT) -GTILES=$$t "-GBUGS=10'b$$b" --top-module system_cluster $(SC_RTL) || exit 1; \
	done; done && echo "lint: clean"

# The build-time size checks (src/rtl/README.md): one bad value at a time, Verilator lint only.
# Each build must fail and print the check's message; a build that passes fails the target.
# The package-equality checks in system cannot be tried without editing a package: they are not
# here. The depths follow AW: 2^AW is the largest (DEPTH_MAX), twice that is refused. The tile's
# range of AW is tried with LANESIM_AW = 9 and 13 in place of the build's AW.
# $(1) = top module, $(2) = files, $(3) = parameter, $(4) = the start of the message it must print,
# $(5) = the lint command (default $(LINT)), $(6) = the option that sets the bad value (default -G)
DEPTH_MAX  := $(shell echo $$((1 << $(AW))))
DEPTH_OVER := $(shell echo $$((2 << $(AW))))
define size_check
	@out=$$($(or $(5),$(LINT)) $(or $(6),-G)$(3) --top-module $(1) $(2) 2>&1); \
	  if [ $$? -eq 0 ]; then echo "size-checks: $(1) with $(3) passed; it must fail"; exit 1; fi; \
	  echo "$$out" | grep -qF '$(4)' || \
	    { echo "size-checks: $(1) with $(3) failed without the message '$(4)':"; \
	      echo "$$out" | grep -m 5 '^%'; exit 1; }; \
	  echo "  $(1) $(3): stopped, $(4)"
endef

.PHONY: size-checks
size-checks: ## each build-time size check fires: lint with TILES, XCHG_DEPTH, PROG_DEPTH, the tile's AW out of range or a depth not a power of two, one at a time
	$(call size_check,cluster,$(SC_RTL),TILES=17,cluster: TILES = 17; it must be 1 to 16)
	$(call size_check,cluster,$(SC_RTL),TILES=0,cluster: TILES = 0; it must be 1 to 16)
	$(call size_check,cluster,$(SC_RTL),XCHG_DEPTH=$(DEPTH_OVER),cluster: XCHG_DEPTH = $(DEPTH_OVER); it must be 2 to $(DEPTH_MAX))
	$(call size_check,cluster,$(SC_RTL),XCHG_DEPTH=1,cluster: XCHG_DEPTH = 1; it must be 2 to $(DEPTH_MAX))
	$(call size_check,system_cluster,$(SC_RTL),TILES=17,system_cluster: TILES = 17; it must be 1 to 16)
	$(call size_check,system_cluster,$(SC_RTL),PROG_DEPTH=$(DEPTH_OVER),system_cluster: PROG_DEPTH = $(DEPTH_OVER); it must be 2 to $(DEPTH_MAX))
	$(call size_check,system_cluster,$(SC_RTL),PROG_DEPTH=1,system_cluster: PROG_DEPTH = 1; it must be 2 to $(DEPTH_MAX))
	$(call size_check,system,$(RTL),TILES=17,system: TILES = 17; it must be 1 to 16)
	$(call size_check,lanesim,$(CPU_VLT) $(LS_RTL),TILES=17,lanesim: TILES = 17; it must be 1 to 16)
	$(call size_check,lanesim,$(CPU_VLT) $(LS_RTL),PROG_DEPTH=1000,lanesim: PROG_DEPTH = 1000; SIZES holds its log2)
	$(call size_check,lanesim,$(CPU_VLT) $(LS_RTL),XCHG_DEPTH=768,lanesim: XCHG_DEPTH = 768; SIZES holds its log2)
	$(call size_check,tile,$(SC_RTL),LANESIM_AW=13,tile: AW = 13; it must be 10 to 12,$(LINT_AW),+define+)
	$(call size_check,tile,$(SC_RTL),LANESIM_AW=9,tile: AW = 9; it must be 10 to 12,$(LINT_AW),+define+)
	@echo "size-checks: every check fires"

# tools/depth.py takes no macro: depth and depth-lanesim are at AW = 10 only.
DEPTH_AW10 = $(if $(AW_VLT),@echo "make $@: AW = 10 only (tools/depth.py takes no macro)"; false)

depth: ## gates on the longest path into every register of system_cluster with 2 tiles, then of lanesim
	$(DEPTH_AW10)
	@$(PYTHON) tools/depth.py --top system_cluster --flist src/rtl/system_cluster.f \
	  --swap ../components/tile/rtl/tile_sdp_ram.sv=src/components/tile/syn/tile_sdp_ram_stub.sv --out build/depth
	@$(MAKE) --no-print-directory depth-lanesim

depth-lanesim: ## gates on the longest path into every register of lanesim with 2 tiles (RAMs as stubs)
	$(DEPTH_AW10)
	@$(PYTHON) tools/depth.py --top lanesim --flist src/rtl/lanesim.f \
	  --swap ../components/tile/rtl/tile_sdp_ram.sv=src/components/tile/syn/tile_sdp_ram_stub.sv \
	  --swap ../components/cpu/rtl/cpu_ram.sv=src/components/cpu/syn/cpu_ram_stub.sv --out build/depth_lanesim

fmax: fmax-system fmax-system-cluster fmax-lanesim ## clock speed of system, system_cluster and lanesim, the next three targets

fmax-system: ## place and route system with 2 tiles for a Lattice ECP5-85 (nextpnr): both clocks
	@tools/fmax.sh system src/rtl/system.f $(B)/fmax -- -G TILES=2 $(AW_SYN)

fmax-system-cluster: ## place and route system_cluster with 2 tiles for a Lattice ECP5-85 (nextpnr)
	@tools/fmax.sh system_cluster src/rtl/system_cluster.f $(B)/fmax_cluster -- -G TILES=2 $(AW_SYN)

fmax-lanesim: ## place and route lanesim with 2 tiles for a Lattice ECP5-85 (nextpnr): both clocks
	@tools/fmax.sh lanesim src/rtl/lanesim.f $(B)/fmax_lanesim -- -G TILES=2 $(AW_SYN)

.PHONY: synth depth-lanesim fmax-lanesim
synth: ## synthesize lanesim with 2 tiles for an AMD 7-series FPGA (Yosys synth_xilinx): LUTs, flip-flops, RAMs
	@tools/synth.sh lanesim src/rtl/lanesim.f $(B)/synth -- -G TILES=2 $(AW_SYN)

.PHONY: clean
clean: ## delete build/
	rm -rf build

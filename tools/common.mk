# What every Makefile of the repository shares: the top level's and each component's. Each
# includes this file before its first target, so `help` stays the default target. A Makefile whose
# builds take AW sets TAKES_AW := yes before the include (tools/run_checks.py reads that line);
# the cpu does not.

COMMON_MK := $(lastword $(MAKEFILE_LIST))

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

# AW, the row address width of the tiles (the macro LANESIM_AW): the build folder B, the
# Verilator define, the compiler's option and the Yosys define. Each Makefile builds its own
# AW_SYN from AW_DEF. With AW 10, the default, every path and command is as it is without AW.
ifeq ($(TAKES_AW),yes)
AW        ?= 10
ifeq ($(AW),10)
  B       := build
  AW_VLT  :=
  AW_LSC  :=
  AW_DEF  :=
else
  B       := build/aw$(AW)
  AW_VLT  := +define+LANESIM_AW=$(AW)
  AW_LSC  := --aw $(AW)
  AW_DEF  := -D LANESIM_AW=$(AW)
endif
endif

VLT_QUIET := -Wno-fatal -Wno-lint -Wno-style

define need_uvm
	@test -f $(UVM_HOME)/uvm_pkg.sv || \
	  (echo "UVM sources not found at $(UVM_HOME); run tools/setup_tools.sh or set UVM_HOME"; false)
endef

# Programs for the cpu (the Makefile sets RV_PREFIX): its RAM is 16 KB from address 0, and a hex
# file holds the whole RAM, one 32-bit word per line.
CPU_RAM_BYTES := 0x4000

define need_rv_gcc
	@command -v $(RV_PREFIX)gcc >/dev/null || \
	  (echo "$(RV_PREFIX)gcc not found: see tools/setup_tools.sh for how to install it"; false)
endef

# $(1) = .elf, $(2) = .bin, $(3) = .hex: the program as the RAM's contents
define rv_hex
	$(RV_PREFIX)objcopy -O binary --pad-to=$(CPU_RAM_BYTES) --gap-fill=0 $(1) $(2)
	od -An -tx4 -v -w4 $(2) > $(3)
endef

# HELP_WIDTH: the width of the target column. HELP_MORE: one more recipe line after the list.
HELP_WIDTH ?= 11

.PHONY: help
help: ## list the targets
	@grep -hE '^[a-z-]+:.*## ' $(COMMON_MK) $(filter-out $(COMMON_MK),$(MAKEFILE_LIST)) | awk -F ':.*## ' '{printf "  make %-$(HELP_WIDTH)s %s\n", $$1, $$2}'
	$(HELP_MORE)

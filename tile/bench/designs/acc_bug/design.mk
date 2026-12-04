# Same accumulator and checks, with a bug planted in acc.v: reset only works when en = 1.
# `make bug-demo` runs it to show the checks catching the bug in exactly the lanes that hit it.
TOP            := acc_checked
SRCS           := bench/designs/acc_bug/acc.v bench/designs/acc/acc_checked.v
TESTS_PKG      := uvm/design/acc_tests_pkg.sv
TESTS_PKG_NAME := acc_tests_pkg
TESTS          := acc_mixed_test
DESIGN_SVA     := uvm/sva/acc_sva.sv

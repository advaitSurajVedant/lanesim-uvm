# The 4-bit accumulator, wrapped with checks that run on the tile (acc_checked.v).
#   TOP             module the compiler turns into a tile program
#   SRCS            its Verilog files
#   TESTS_PKG       UVM package with this design's lane tests and UVM tests
#   TESTS           what `make regress` runs
#   DESIGN_SVA      SystemVerilog assertions bound into the reference copies of the RTL
TOP            := acc_checked
SRCS           := bench/designs/acc/acc.v bench/designs/acc/acc_checked.v
TESTS_PKG      := uvm/design/acc_tests_pkg.sv
TESTS_PKG_NAME := acc_tests_pkg
TESTS          := acc_smoke_test acc_random_test acc_mixed_test acc_corner_test acc_reset_test
DESIGN_SVA     := uvm/sva/acc_sva.sv

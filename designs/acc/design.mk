# The 4-bit accumulator, wrapped with checks that run on the tile (acc_checked.v).
#   TOP             module the compiler turns into a tile program
#   SRCS            its Verilog files
TOP            := acc_checked
SRCS           := designs/acc/acc.v designs/acc/acc_checked.v

// A black box with the tile's ports, so that `make synth` counts the cluster without its tiles
// (tools/synth.sh). Not simulated. tile/README.md has the tile's own numbers.
(* blackbox *)
module tile
  import tile_pkg::*;
#(
  parameter int         LANES      = DEFAULT_LANES,
  parameter int         PROG_DEPTH = 1024,
  parameter int         MIN_DIST   = DEFAULT_MIN_DIST,
  parameter int         TT_COPIES  = 4
) (
  input  logic                          clk,
  input  logic                          rst_n,
  input  logic [AW-1:0]                 cfg_ff_base,
  input  logic                          prog_we,
  input  logic [$clog2(PROG_DEPTH)-1:0] prog_addr,
  input  instr_t                        prog_wdata,
  input  logic                          row_we,
  input  logic                          row_re,
  input  row_t                          row_addr,
  input  logic [LANES-1:0]              row_wdata,
  output logic [LANES-1:0]              row_rdata,
  output logic                          row_rvalid,
  input  logic                          start,
  output logic                          busy,
  output logic                          done,
  output logic                          error,
  output logic [31:0]                   cycles
);
endmodule

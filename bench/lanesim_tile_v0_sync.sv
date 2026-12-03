// lanesim_tile_v0_sync: the v0 tile behind the same host port as v1.
//
// v0 reads rows combinationally; v1 reads them from block RAM, 2 clocks after row_re. This wrapper
// registers v0's answer twice, so one driver, one monitor and one testbench serve both tiles and
// v0 can be the reference for v1 in the same simulation. Nothing inside v0 changes.
module lanesim_tile_v0_sync
  import lanesim_pkg::*;
#(
  parameter int LANES      = DEFAULT_LANES,
  parameter int PROG_DEPTH = 1024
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
  logic [LANES-1:0] rdata_now, rdata_q;
  logic [1:0]       re_pipe;

  lanesim_tile_v0 #(.LANES(LANES), .PROG_DEPTH(PROG_DEPTH)) u_v0 (
    .clk, .rst_n, .cfg_ff_base, .prog_we, .prog_addr, .prog_wdata,
    .row_we, .row_addr, .row_wdata, .row_rdata(rdata_now),
    .start, .busy, .done, .error, .cycles
  );

  always_ff @(posedge clk) begin
    rdata_q   <= rdata_now;
    row_rdata <= rdata_q;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) re_pipe <= '0;
    else        re_pipe <= {re_pipe[0], row_re && !busy};
  end
  assign row_rvalid = re_pipe[1];
endmodule

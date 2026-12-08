// tile_if: the tile's host port, as the UVM drivers and monitors see it.
//
// Everything is driven on the falling edge of clk and sampled on the rising edge, so values are
// always stable when the tile or the monitor looks at them.
//
// Row reads are synchronous: raise row_re with row_addr, and row_rdata holds the row when
// row_rvalid is 1, ROW_RD_LAT clocks later (tile_pkg). src/components/tile/README.md defines the port.
interface tile_if (input logic clk);
  import tile_pkg::*;

  localparam int LANES = DEFAULT_LANES;

  logic             rst_n;
  logic [AW-1:0]    ff_base;     // cfg_ff_base, when the testbench sets it per program
  // tile host port
  logic             prog_we;
  logic [$clog2(DEFAULT_PROG_DEPTH)-1:0] prog_addr;
  instr_t           prog_wdata;
  logic             row_we;
  logic             row_re;
  row_t             row_addr;
  logic [LANES-1:0] row_wdata;
  logic [LANES-1:0] row_rdata;
  logic             row_rvalid;
  logic             start;
  logic             busy;
  logic             done;
  logic             error;
  logic [31:0]      cycles;

  // Testbench-only markers (not tile ports), so the monitor can stay passive:
  logic             out_re;      // this clock asks for output bit out_idx (it arrives with row_rvalid)
  logic [15:0]      out_idx;
  logic             cycle_end;   // all outputs of this simulated cycle have been read
endinterface

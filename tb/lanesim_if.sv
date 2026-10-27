// lanesim_if: the tile's host port, as the UVM driver and monitor see it.
//
// Everything is driven on the falling edge of clk and sampled on the rising edge, so values are
// always stable when the tile or the monitor looks at them.
interface lanesim_if (input logic clk);
  import lanesim_pkg::*;

  localparam int LANES = DEFAULT_LANES;

  logic             rst_n;
  // tile host port
  logic             prog_we;
  logic [9:0]       prog_addr;
  instr_t           prog_wdata;
  logic             row_we;
  row_t             row_addr;
  logic [LANES-1:0] row_wdata;
  logic [LANES-1:0] row_rdata;
  logic             start;
  logic             busy;
  logic             done;
  logic             error;
  logic [31:0]      cycles;

  // Testbench-only markers (not tile ports), so the monitor can stay passive:
  logic             out_re;      // this clock reads output bit out_idx
  logic [15:0]      out_idx;
  logic             cycle_end;   // all outputs of this simulated cycle have been read
endinterface


// ref_lanes_if: LANES copies of the original RTL running in this simulator, one per lane.
interface ref_lanes_if (input logic clk);
  import lanesim_pkg::*;
  import design_map_pkg::*;

  localparam int LANES = DEFAULT_LANES;

  logic             ref_clk;                // one rising edge per simulated cycle
  logic             sample;                 // driver: outputs are settled, sample them now
  logic [N_IN-1:0]  in_vec  [LANES];
  wire  [N_OUT-1:0] out_vec [LANES];
endinterface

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

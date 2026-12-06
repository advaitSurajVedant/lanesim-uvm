// lanesim_ref_if: one reference copy, ref_lanes.sv of the build's design with 64 lanes. The
// reference driver sets in_vec and the strobes; tb_lanesim_top wires out_vec and ff_vec (every
// flip-flop of every lane, by its RTL name) from the copy. Nothing here touches lanesim.
interface lanesim_ref_if;
  import cluster_map_pkg::*;
  localparam int NFF = N_FF > 0 ? N_FF : 1;

  logic             clk    = 1'b0;       // the copy's clock: one rising edge per item
  logic             sample = 1'b0;       // the outputs and flip-flops before the edge are settled
  logic             post   = 1'b0;       // the flip-flops after the edge are settled
  int unsigned      cyc, step;           // for the monitor: the item's cycle and step
  logic [N_IN-1:0]  in_vec  [64];
  wire  [N_OUT-1:0] out_vec [64];
  wire  [NFF-1:0]   ff_vec  [64];
endinterface

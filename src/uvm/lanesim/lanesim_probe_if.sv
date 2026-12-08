// lanesim_probe_if: signals inside lanesim the cycle monitor follows, wired by tb_lanesim_top.
// Probes only: nothing in the testbench drives a wire inside lanesim. The backdoor objects that
// read the memories are in lanesim_cfg (tile_probe, cluster_probe).
interface lanesim_probe_if;
  logic cluster_clk;
  logic rst_n;                           // lanesim's rst_n pin
  logic start;                           // the cluster's start (from the hostlink)
  logic done;                            // the cluster's done (before the planted bug of BUGS bit 2)
  logic [cluster_pkg::MAX_TILES-1:0] tile_error;             // bit k: tile k's error as the tile drives it (before the
                                         // planted bug of BUGS bit 9); 0 for k at or above TILES
endinterface

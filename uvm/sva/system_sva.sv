// system_sva: assertions on the boundary between the hostlink and the cluster, bound into
// system. They read the wires as the cluster's ports see them.
//
//   a_quiet_while_busy   nothing on the load port, the row port or start while busy is high
//   a_read_answered      every row_re is answered by row_rvalid exactly HOST_RD_LAT clocks later
//   a_answer_has_read    every row_rvalid has its row_re HOST_RD_LAT clocks earlier
//   a_no_start_reading   no start while a row_re is not yet answered
//   a_reset_on_edge      the cluster's reset is released on a rising edge of cluster_clk
//
// The hostlink's, the cluster's and the tiles' own assertions (hostlink_sva, cluster_sva,
// tile_sva) stay bound in the system simulation too.
`ifdef LANESIM_UVM
  `define SYSTEM_SVA_ERR(msg) `uvm_error("SYSTEM_SVA", msg)
`else
  `define SYSTEM_SVA_ERR(msg) $error("SYSTEM_SVA: %s", msg);
`endif

module system_sva
  import cluster_pkg::HOST_RD_LAT;
`ifdef LANESIM_UVM
  import uvm_pkg::*;
`endif
(
  input logic cluster_clk,
  input logic clu_rst_n,
  input logic load_we,
  input logic row_we,
  input logic row_re,
  input logic row_rvalid,
  input logic start,
  input logic busy
);
`ifdef LANESIM_UVM
  `include "uvm_macros.svh"
`endif

  default clocking cb @(posedge cluster_clk); endclocking
  default disable iff (!clu_rst_n);

  a_quiet_while_busy: assert property (busy |-> !load_we && !row_we && !row_re && !start)
    else `SYSTEM_SVA_ERR("the hostlink drove the load port, the row port or start while the cluster was busy")
  a_read_answered: assert property (row_re |-> ##HOST_RD_LAT row_rvalid)
    else `SYSTEM_SVA_ERR($sformatf("a row_re was not answered by row_rvalid %0d clocks later", HOST_RD_LAT))
  a_answer_has_read: assert property (row_rvalid |-> $past(row_re, HOST_RD_LAT))
    else `SYSTEM_SVA_ERR($sformatf("row_rvalid without a row_re %0d clocks earlier", HOST_RD_LAT))

  // row_re not yet answered, counted from the wires alone
  int unsigned pending;
  always_ff @(posedge cluster_clk or negedge clu_rst_n) begin
    if (!clu_rst_n) pending <= 0;
    else            pending <= pending + int'(row_re) - int'(row_rvalid && pending + int'(row_re) > 0);
  end
  a_no_start_reading: assert property (start |-> pending == 0 && !row_re)
    else `SYSTEM_SVA_ERR($sformatf("start while %0d row_re were not yet answered", pending))

  // The release comes from a flip-flop on cluster_clk, so it falls in the time step of an edge.
  realtime t_edge = -1.0;
  always @(posedge cluster_clk) t_edge = $realtime;
  always @(posedge clu_rst_n)
    a_reset_on_edge: assert ($realtime == t_edge)
      else `SYSTEM_SVA_ERR($sformatf("the cluster's reset was released at %0t, not on a cluster_clk edge (last at %0t)",
                                     $realtime, t_edge))
endmodule

bind system system_sva u_system_sva (
  .cluster_clk, .clu_rst_n, .load_we, .row_we, .row_re, .row_rvalid, .start, .busy
);

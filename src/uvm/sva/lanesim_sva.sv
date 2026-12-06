// lanesim_sva: assertions on lanesim's report pins, bound into lanesim (src/uvm/README.md,
// Machine, Assertions). They read the pins as they leave lanesim.
//
//   a_one_end            pass and fail are never high together
//   a_end_has_done       pass or fail only with done
//   a_end_holds          once done is high, done, pass, fail and value hold until reset
//   a_fault_holds        once fault is high it holds until reset
//   a_no_take_in_reset   img_ready is low while the cpu's reset is low
//
// cpu_sva, hostlink_regs_sva, hostlink_sva, system_sva, system_cluster_sva, cluster_sva and
// tile_sva stay bound in.
`ifdef LANESIM_UVM
  `define LANESIM_SVA_ERR(msg) `uvm_error("LANESIM_SVA", msg)
`else
  `define LANESIM_SVA_ERR(msg) $error("LANESIM_SVA: %s", msg);
`endif

module lanesim_sva
`ifdef LANESIM_UVM
  import uvm_pkg::*;
`endif
(
  input logic        host_clk,
  input logic        host_rst_n,
  input logic        img_ready,
  input logic        done,
  input logic        pass,
  input logic        fail,
  input logic [31:0] value,
  input logic        fault
);
`ifdef LANESIM_UVM
  `include "uvm_macros.svh"
`endif

  default clocking cb @(posedge host_clk); endclocking

  a_one_end: assert property (disable iff (!host_rst_n) !(pass && fail))
    else `LANESIM_SVA_ERR("pass and fail are high together")
  a_end_has_done: assert property (disable iff (!host_rst_n) (pass || fail) |-> done)
    else `LANESIM_SVA_ERR($sformatf("pass %0b fail %0b without done", pass, fail))
  a_end_holds: assert property (disable iff (!host_rst_n)
                                done |=> done && $stable(pass) && $stable(fail) && $stable(value))
    else `LANESIM_SVA_ERR($sformatf("the report changed after done: done %0b pass %0b fail %0b value %h",
                                    done, pass, fail, value))
  a_fault_holds: assert property (disable iff (!host_rst_n) fault |=> fault)
    else `LANESIM_SVA_ERR("fault fell before a reset")
  a_no_take_in_reset: assert property (!host_rst_n |-> !img_ready)
    else `LANESIM_SVA_ERR("img_ready high while the cpu's reset is low")
endmodule

bind lanesim lanesim_sva u_lanesim_sva (
  .host_clk, .host_rst_n, .img_ready, .done, .pass, .fail, .value, .fault
);

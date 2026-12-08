// hostlink_uvm_pkg: a UVM environment that checks the hostlink word by word.
//
// The command agent plays the host on the command port and the result agent on the result port,
// both on the host clock. The cluster agent's model stands in for the cluster on the cluster
// clock. Every monitor reports what it saw; the scoreboard predicts, from the commands alone,
// every action on the cluster's ports and every result, in order.
//
//                 +--------------------------------------------------------------------+
//                 | hostlink_env                                                       |
//   test          |  cmd agent ---- cmd, valid/ready ---->+----------+                 |
//    |            |                                       |          |<--> cluster     |
//    v            |  rsp agent <--- rsp, valid/ready -----| hostlink |     agent       |
//  vseq --> vsqr -|                                       +----------+     (model)     |
//                 |     monitors ---> hostlink_scoreboard, hostlink_coverage           |
//                 +--------------------------------------------------------------------+
//
// The scoreboard's reference of the cluster is written from src/components/cluster/README.md and knows nothing
// about the hostlink's FIFOs or executor.
package hostlink_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import hostlink_pkg::*;

  localparam int DEPTH = 16;              // words in each FIFO of the hostlink under test

  // Clocks from row_re to row_rvalid on the cluster's row port (src/components/cluster/README.md), for the
  // cluster model.
  localparam int CLUSTER_RD_LAT = cluster_pkg::HOST_RD_LAT;

  // One thing a monitor saw.
  typedef enum {
    OBS_CMD,            // host: a command taken
    OBS_RSP,            // host: a result taken
    OBS_LEVEL,          // host: words in each FIFO, every host clock
    OBS_CMD_STALL,      // host: cmd_valid waited this many clocks for cmd_ready
    OBS_RSP_STALL,      // host: a result waited this many clocks for rsp_ready
    OBS_RESET,          // rst_n went low
    OBS_LOAD,           // cluster: load_we
    OBS_WRITE,          // cluster: row_we
    OBS_READ,           // cluster: row_re
    OBS_START,          // cluster: start
    OBS_RDATA,          // cluster: row_rvalid
    OBS_DONE,           // cluster: done
    OBS_RB,             // cluster clock: results in the return buffer changed (probe)
    OBS_WAIT            // cluster clock: a RUN or a LOAD starts to wait for a barrier (probe)
  } obs_kind_e;

  // The clock ratio f_host : f_cluster.
  typedef enum {R_1_4, R_1_2, R_1_1, R_2_1, R_4_1, R_UNRELATED} ratio_e;

  function automatic ratio_e ratio_of(real host_ns, real cluster_ns);
    real r = cluster_ns / host_ns;
    real want [5] = '{0.25, 0.5, 1.0, 2.0, 4.0};
    foreach (want[i]) if (r > want[i] * 0.999 && r < want[i] * 1.001) return ratio_e'(i);
    return R_UNRELATED;
  endfunction

  function automatic string cmd_str(cmd_t c);
    case (c.op)
      CMD_WRITE: return $sformatf("WRITE tile %0d row %0d value %h", c.tile, c.addr[ROWF_W-1:0], c.data[63:0]);
      CMD_RUN:   return $sformatf("RUN %0d", c.data[31:0]);
      CMD_READ:  return $sformatf("READ tile %0d row %0d", c.tile, c.addr[ROWF_W-1:0]);
      default:   return $sformatf("LOAD kind %0d tile %0d addr %0d word %h", c.addr[ADDR_W-1:LADDR_W], c.tile,
                                  c.addr[LADDR_W-1:0], c.data);
    endcase
  endfunction

  `include "uvm/hostlink/agent/hostlink_cfg.sv"
  `include "uvm/hostlink/agent/hostlink_cmd_item.sv"
  `include "uvm/hostlink/agent/hostlink_obs.sv"

  typedef uvm_sequencer #(hostlink_cmd_item) hostlink_cmd_sequencer;

  `include "uvm/hostlink/agent/hostlink_cmd_driver.sv"
  `include "uvm/hostlink/agent/hostlink_cmd_monitor.sv"
  `include "uvm/hostlink/agent/hostlink_cmd_agent.sv"
  `include "uvm/hostlink/agent/hostlink_rsp_driver.sv"
  `include "uvm/hostlink/agent/hostlink_rsp_monitor.sv"
  `include "uvm/hostlink/agent/hostlink_rsp_agent.sv"
  `include "uvm/hostlink/agent/hostlink_cluster_model.sv"
  `include "uvm/hostlink/agent/hostlink_cluster_monitor.sv"
  `include "uvm/hostlink/agent/hostlink_cluster_agent.sv"
  `include "uvm/hostlink/env/hostlink_scoreboard.sv"
  `include "uvm/hostlink/env/hostlink_coverage.sv"
  `include "uvm/hostlink/env/hostlink_vsqr.sv"
  `include "uvm/hostlink/env/hostlink_env.sv"
  `include "uvm/hostlink/env/hostlink_skip_name_check.sv"
  `include "uvm/hostlink/seq/hostlink_cmd_seq.sv"
  `include "uvm/hostlink/seq/hostlink_vseq_base.sv"

endpackage

// hostlink_regs_uvm_pkg: the UVM environment of the register front-end level: hostlink_regs in
// front of hostlink, the cluster model behind. uvm/README.md (Register front-end level) is the
// test plan.
//
// The bus agent plays the CPU on hostlink_regs' bus. The link level's command and result
// monitors watch, passive, the cmd and rsp wires between hostlink_regs and hostlink, so the link
// level's scoreboard still predicts every action on the cluster's ports and every result.
// hostlink_regs_scoreboard adds the checks of the bus against those wires.
//
//   vseq --> bus agent <--> hostlink_regs <-- cmd, rsp wires --> hostlink <--> cluster model
//                |                              (monitors)                       (monitor)
//                +---------------> hostlink_regs_scoreboard, hostlink_regs_coverage <-----+
package hostlink_regs_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import hostlink_pkg::*;
  import hostlink_uvm_pkg::*;

  `uvm_analysis_imp_decl(_wire)
  `uvm_analysis_imp_decl(_bus)

  `include "uvm/regs/agent/hostlink_regs_cfg.sv"
  `include "uvm/regs/agent/hostlink_bus_item.sv"
  `include "uvm/regs/agent/hostlink_bus_obs.sv"
  `include "uvm/regs/agent/hostlink_bus_driver.sv"
  `include "uvm/regs/agent/hostlink_bus_monitor.sv"
  `include "uvm/regs/agent/hostlink_bus_agent.sv"
  `include "uvm/regs/env/hostlink_regs_scoreboard.sv"
  `include "uvm/regs/env/hostlink_regs_coverage.sv"
  `include "uvm/regs/env/hostlink_regs_vsqr.sv"
  `include "uvm/regs/env/hostlink_regs_env.sv"
  `include "uvm/regs/seq/hostlink_bus_seq.sv"
  `include "uvm/regs/seq/hostlink_regs_vseq_base.sv"

endpackage

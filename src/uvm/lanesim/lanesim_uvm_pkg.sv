// lanesim_uvm_pkg: pin-level tests of the whole machine. Question 1 is not yet answered at this
// level; the machine is checked only by its own pins.
//
//            +------+   image, plan    +----------------------------------------------------+
//   test --> | vseq | --> stream ----> | lanesim: cpu (firmware) -> hostlink_regs -> system |
//            +------+     agent        +----------------------------------------------------+
//               |       (cpu, active)     |  cmd, rsp wires (probes)          | pins
//               | expected end            v                                   v
//               |                 cmd + rsp monitors                    pin monitor
//               |                 (hostlink, passive)                         |
//               |                        v                                    v
//               +------------------> counters      pin scoreboard <-----------+
//
// Reused, compiled unchanged: the cpu's stream agent, item and sequence (cpu_uvm_pkg); the
// hostlink's command and result agents (hostlink_uvm_pkg). New here: the image reader, the pin
// monitor, the pin scoreboard, the counters and the sequences. Nothing here runs the design: the
// ends are judged by the firmware's report alone (src/uvm/README.md, Machine).
package lanesim_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import hostlink_pkg::CMD_WRITE, hostlink_pkg::CMD_RUN, hostlink_pkg::CMD_READ;
  import hostlink_uvm_pkg::hostlink_obs, hostlink_uvm_pkg::hostlink_cmd_agent, hostlink_uvm_pkg::hostlink_rsp_agent;
  import cpu_uvm_pkg::cpu_cfg, cpu_uvm_pkg::cpu_stream_agent, cpu_uvm_pkg::cpu_stream_sequencer;
  import cpu_uvm_pkg::cpu_stream_seq;

  `include "uvm/lanesim/agent/lanesim_image.sv"
  `include "uvm/lanesim/agent/lanesim_cfg.sv"
  `include "uvm/lanesim/agent/lanesim_end.sv"
  `include "uvm/lanesim/agent/lanesim_expect.sv"
  `include "uvm/lanesim/agent/lanesim_pin_monitor.sv"
  `include "uvm/lanesim/env/lanesim_scoreboard.sv"
  `include "uvm/lanesim/env/lanesim_counters.sv"
  `include "uvm/lanesim/env/lanesim_vsqr.sv"
  `include "uvm/lanesim/env/lanesim_env.sv"
  `include "uvm/lanesim/seq/lanesim_vseq_base.sv"
endpackage

// Perf: clocks per simulated cycle of the machine, with its cpu as the controller (make perf,
// ls_perf_test). From the command monitor (each RUN's N) and the cycle monitor (each start and
// done of the cluster, at the falling edge of cluster_clk where it was high). Per run:
//   RUN of 1 per step  start to start, over the run: a step of the firmware (input WRITEs, RUN,
//                      the result, the output READs) per simulated cycle
//   inside a RUN of N  the RUN's first start to its last done, over N
// Printed in cluster clocks and host clocks, with the periods of the run. It judges nothing.
`uvm_analysis_imp_decl(_pf_cmd)
`uvm_analysis_imp_decl(_pf_cyc)

class lanesim_perf extends uvm_component;
  `uvm_component_utils(lanesim_perf)
  uvm_analysis_imp_pf_cmd #(hostlink_obs, lanesim_perf)      cmd_imp;
  uvm_analysis_imp_pf_cyc #(lanesim_cycle_obs, lanesim_perf) cyc_imp;
  lanesim_cfg  cfg;
  int unsigned n[$];                     // N of every RUN since the reset
  realtime     starts[$], dones[$];
  string       lines[$];

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cmd_imp = new("cmd_imp", this);
    cyc_imp = new("cyc_imp", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(lanesim_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("NOCFG", "lanesim_cfg not set")
  endfunction

  function void write_pf_cmd(hostlink_obs o);
    if (o.kind == hostlink_uvm_pkg::OBS_RESET) begin
      summarize();
      n.delete(); starts.delete(); dones.delete();
    end else if (o.kind == hostlink_uvm_pkg::OBS_CMD && o.c.op == CMD_RUN)
      n.push_back(o.c.data[31:0]);
  endfunction

  function void write_pf_cyc(lanesim_cycle_obs o);
    if (o.kind == CYC_START) starts.push_back(o.t_event);
    else if (o.kind == CYC_ROWS && o.cyc > 0) dones.push_back(o.t_event);
  endfunction

  function string clocks(realtime t, int unsigned per);
    return $sformatf("%0.2f cluster clocks, %0.2f host clocks", t / per / cfg.vif.cluster_ns,
                     t / per / cfg.vif.host_ns);
  endfunction

  // One run's numbers, if it is one of the two shapes above and ran to the end of its RUNs.
  function void summarize();
    bit ones = n.size() > 1;
    foreach (n[k]) if (n[k] != 1) ones = 1'b0;
    if (ones && starts.size() == n.size() && starts.size() > 1)
      lines.push_back($sformatf("RUN of 1 per step, %0d steps, host %0.1f ns, cluster %0.1f ns: %s per simulated cycle",
                                n.size(), cfg.vif.host_ns, cfg.vif.cluster_ns,
                                clocks(starts[$] - starts[0], starts.size() - 1)));
    else if (n.size() == 1 && n[0] > 1 && dones.size() == n[0] && starts.size() == n[0])
      lines.push_back($sformatf("inside a RUN of %0d, host %0.1f ns, cluster %0.1f ns: %s per simulated cycle",
                                n[0], cfg.vif.host_ns, cfg.vif.cluster_ns,
                                clocks(dones[$] - starts[0], n[0])));
  endfunction

  function void report_phase(uvm_phase phase);
    summarize();
    foreach (lines[k]) `uvm_info("PERF", lines[k], UVM_NONE)
  endfunction
endclass

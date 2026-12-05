// R5: a program that only acts on what STATUS says never waits on the bus.
class hostlink_regs_poll_test extends hostlink_regs_base_test;
  `uvm_component_utils(hostlink_regs_poll_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void set_knobs();
    cfg.run_min = 20; cfg.run_max = 150;
    rcfg.bus_gap_min = 0; rcfg.bus_gap_max = 4;
  endfunction
  function hostlink_regs_vseq_base make_regs_vseq();
    hostlink_regs_poll_vseq vs = hostlink_regs_poll_vseq::type_id::create("vs");
    return vs;
  endfunction
  function void check_phase(uvm_phase phase);
    if (rsb().waited > 0)
      `uvm_error("POLL", $sformatf("%0d bus transfers waited in a program that polls STATUS", rsb().waited))
  endfunction
endclass

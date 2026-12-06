// R3: random commands through the bus at 4 clock ratios, a slow cluster so the command FIFO fills
// and pushes wait, bus gaps 0 to 4. error goes high in simulated cycle 150.
class hostlink_regs_traffic_test extends hostlink_regs_base_test;
  `uvm_component_utils(hostlink_regs_traffic_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void set_knobs();
    cfg.run_min = 20; cfg.run_max = 200;
    cfg.err_cycles.push_back(150);
  endfunction
  function hostlink_regs_vseq_base make_regs_vseq();
    hostlink_regs_traffic_vseq vs = hostlink_regs_traffic_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass

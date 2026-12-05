// H6: every command after every command, back to back; every tile; every load kind.
class hostlink_cmds_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_cmds_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void set_knobs();
    cfg.run_min = 1; cfg.run_max = 10;
  endfunction
  function hostlink_vseq_base make_vseq();
    hostlink_cmds_vseq vs = hostlink_cmds_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass

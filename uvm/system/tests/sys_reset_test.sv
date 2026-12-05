// Resets during a RUN and with READs in flight; the design loaded again; 0 mismatches after.
class sys_reset_test extends system_base_test;
  `uvm_component_utils(sys_reset_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 300;
  endfunction
  function system_vseq_base make_vseq();
    system_reset_vseq vs = system_reset_vseq::type_id::create("vseq");
    return vs;
  endfunction
endclass

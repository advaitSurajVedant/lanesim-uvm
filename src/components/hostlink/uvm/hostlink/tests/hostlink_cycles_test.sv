// H10: the cluster's count restarts at chosen values (0, ffff_fff0, 5555_5554, aaaa_aaa8, 0) over
// resets, with short RUNs after each: every bit of cycles rises and falls in a RUN result, and the
// count wraps from 32'hffff_ffff to 0 once (hostlink_run_vseq, cycles_walk).
class hostlink_cycles_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_cycles_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function hostlink_vseq_base make_vseq();
    hostlink_run_vseq vs = hostlink_run_vseq::type_id::create("vs");
    vs.cycles_walk = 1'b1;
    return vs;
  endfunction
endclass

// H10: one RUN of 65,540 cycles of 1 clock: the cluster's cycles count passes 2^16 and the
// result carries it. +LONG_N=n for another count.
class hostlink_cycles_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_cycles_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function hostlink_vseq_base make_vseq();
    hostlink_run_vseq vs = hostlink_run_vseq::type_id::create("vs");
    int unsigned v;
    vs.long_n = 65540;
    if ($value$plusargs("LONG_N=%d", v)) vs.long_n = v;
    return vs;
  endfunction
endclass

// The input stream together with external-bus traffic, both with waits.
class cpu_stream_ext_test extends cpu_base_test;
  `uvm_component_utils(cpu_stream_ext_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function cpu_vseq_base make_vseq();
    cpu_stream_ext_vseq vs = cpu_stream_ext_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass

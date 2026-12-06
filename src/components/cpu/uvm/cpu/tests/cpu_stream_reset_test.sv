// Resets while a read of IN_DATA waits and between words, with the stream offered in reset.
class cpu_stream_reset_test extends cpu_base_test;
  `uvm_component_utils(cpu_stream_reset_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function cpu_vseq_base make_vseq();
    cpu_stream_reset_vseq vs = cpu_stream_reset_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass

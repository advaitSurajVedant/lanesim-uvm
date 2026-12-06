// The input stream: words back to back and with gaps, read by waiting, by polling, by byte and
// half-word loads.
class cpu_stream_test extends cpu_base_test;
  `uvm_component_utils(cpu_stream_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function cpu_vseq_base make_vseq();
    cpu_stream_vseq vs = cpu_stream_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass

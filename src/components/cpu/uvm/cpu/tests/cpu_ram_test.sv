// Words, halves and bytes over the whole RAM, up to its last word, and the word after it.
class cpu_ram_test extends cpu_base_test;
  `uvm_component_utils(cpu_ram_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function cpu_vseq_base make_vseq();
    cpu_ram_vseq vs = cpu_ram_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass

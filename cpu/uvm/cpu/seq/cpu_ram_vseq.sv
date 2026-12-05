// cpu_ram_test: words, halves and bytes over the whole RAM; the word after it is unmapped, so the
// run ends in pass with fault set
class cpu_ram_vseq extends cpu_vseq_base;
  `uvm_object_utils(cpu_ram_vseq)
  function new(string name = "cpu_ram_vseq");
    super.new(name);
  endfunction
  task body();
    run_prog("cpu_ram", END_PASS_FAULT, 0, $urandom);
  endtask
endclass

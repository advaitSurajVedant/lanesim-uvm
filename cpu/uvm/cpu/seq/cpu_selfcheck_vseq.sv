// cpu_selfcheck_test: the core's own results, checked by the program (a smoke test of the core)
class cpu_selfcheck_vseq extends cpu_vseq_base;
  `uvm_object_utils(cpu_selfcheck_vseq)
  function new(string name = "cpu_selfcheck_vseq");
    super.new(name);
  endfunction
  task body();
    run_prog("cpu_selfcheck", END_PASS);
  endtask
endclass

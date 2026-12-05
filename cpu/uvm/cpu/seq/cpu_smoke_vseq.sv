// cpu_smoke_test: a short program sets value and ends in pass
class cpu_smoke_vseq extends cpu_vseq_base;
  `uvm_object_utils(cpu_smoke_vseq)
  function new(string name = "cpu_smoke_vseq");
    super.new(name);
  endfunction
  task body();
    run_prog("cpu_smoke", END_PASS);
  endtask
endclass

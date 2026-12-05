// cpu_status_test: the status and value registers, written and read at every width
class cpu_status_vseq extends cpu_vseq_base;
  `uvm_object_utils(cpu_status_vseq)
  function new(string name = "cpu_status_vseq");
    super.new(name);
  endfunction
  task body();
    run_prog("cpu_status", END_PASS);
  endtask
endclass

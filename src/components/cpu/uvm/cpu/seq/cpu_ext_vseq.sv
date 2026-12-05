// cpu_ext_test: the external program with 0 waits, with 1 wait, with random waits of 0 to 20
// clocks (one transfer in four without a wait), and with random waits of 6 to 20 clocks
class cpu_ext_vseq extends cpu_vseq_base;
  `uvm_object_utils(cpu_ext_vseq)
  function new(string name = "cpu_ext_vseq");
    super.new(name);
  endfunction
  task body();
    int unsigned n = count != 0 ? count : 100;
    load("cpu_ext");
    waits(0, 0);
    rerun(END_PASS, 0, $urandom, n);
    waits(1, 1);
    rerun(END_PASS, 0, $urandom, n);
    waits(0, 20, 75);
    rerun(END_PASS, 0, $urandom, n);
    waits(6, 20);
    rerun(END_PASS, 0, $urandom, n);
    waits(0, 0);
  endtask
endclass

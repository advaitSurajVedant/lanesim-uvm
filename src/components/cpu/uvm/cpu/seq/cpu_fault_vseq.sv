// cpu_fault_test: each cause of fault in its own run (prog/cpu_fault.S, its modes), each followed
// by a clean run after reset that must end in pass with fault low
class cpu_fault_vseq extends cpu_vseq_base;
  `uvm_object_utils(cpu_fault_vseq)
  function new(string name = "cpu_fault_vseq");
    super.new(name);
  endfunction
  task body();
    load("cpu_fault");
    rerun(END_PASS);
    // unmapped read and unmapped writes, at each of the 5 unmapped addresses of the program
    for (int unsigned k = 0; k < 5; k++) begin
      rerun(END_PASS_FAULT, 1, 0, k);
      rerun(END_PASS);
      rerun(END_PASS_FAULT, 2, 0, k);
      rerun(END_PASS);
    end
    // the traps: illegal, ebreak, misaligned lw, sh, sw, jump; a jump to an unmapped address
    for (int unsigned m = 3; m <= 9; m++) begin
      rerun(END_TRAP, m, 0, $urandom_range(4));
      rerun(END_PASS);
    end
  endtask
endclass

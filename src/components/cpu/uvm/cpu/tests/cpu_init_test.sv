// The program in the RAM from time 0: tb_cpu_top built with RAM_INIT = build/prog/cpu_smoke.hex
// (make coverage builds it so). cpu_smoke runs with nothing loaded through the hierarchy and must
// end in pass, checked by the scoreboard against a model loaded from the same file.
class cpu_init_test extends cpu_base_test;
  `uvm_component_utils(cpu_init_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function cpu_vseq_base make_vseq();
    cpu_smoke_vseq vs = cpu_smoke_vseq::type_id::create("vs");
    vs.in_ram = 1'b1;
    return vs;
  endfunction
endclass

// S11: a real tile raises error, every tile, two causes; the error reaches the host in the RUN
// result; after a reset and a reload the design runs right again.
class sys_tile_error_test extends system_base_test;
  `uvm_component_utils(sys_tile_error_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 70;
  endfunction
  function system_vseq_base make_vseq();
    system_tile_error_vseq vs = system_tile_error_vseq::type_id::create("vseq");
    return vs;
  endfunction
endclass

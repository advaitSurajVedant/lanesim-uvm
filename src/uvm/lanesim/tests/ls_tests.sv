// The machine's tests (src/uvm/README.md, Machine, Requirements). Each runs one sequence.

// J1: the image of the build's design, 8 steps of 1 cycle, compared.
class ls_smoke_test extends lanesim_base_test;
  `uvm_component_utils(ls_smoke_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass

// J2: 64 steps of 1 to 16 cycles, the stream with gaps of 1 to 200 clocks before 20 % of the words.
class ls_run_test extends lanesim_base_test;
  `uvm_component_utils(ls_run_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void set_knobs();
    cfg.gap_min = 1;
    cfg.gap_max = 200;
    cfg.p_gap   = 20;
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_run_vseq::type_id::create("vseq");
  endfunction
endclass

// J3: 12 steps of 1 to 256 cycles.
class ls_long_test extends lanesim_base_test;
  `uvm_component_utils(ls_long_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_long_vseq::type_id::create("vseq");
  endfunction
endclass

// J4: the same value for the same stream after a reset, another for another seed.
class ls_again_test extends lanesim_base_test;
  `uvm_component_utils(ls_again_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_again_vseq::type_id::create("vseq");
  endfunction
endclass

// J5: the other tile count, a changed image, bad plans refused; then the good image, compared.
class ls_image_test extends lanesim_base_test;
  `uvm_component_utils(ls_image_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_image_vseq::type_id::create("vseq");
  endfunction
endclass

// J13: the accept rule: 5 sizes words the firmware must refuse, then the good image, compared.
class ls_sizes_test extends lanesim_base_test;
  `uvm_component_utils(ls_sizes_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_sizes_vseq::type_id::create("vseq");
  endfunction
endclass

// J6: a reset of each kind, each followed by a compared run.
class ls_reset_test extends lanesim_base_test;
  `uvm_component_utils(ls_reset_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_reset_vseq::type_id::create("vseq");
  endfunction
endclass

// J7: clock ratios 1:1, 1:3, 3:1.
class ls_ratio_test extends lanesim_base_test;
  `uvm_component_utils(ls_ratio_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_ratio_vseq::type_id::create("vseq");
  endfunction
endclass

// J8: a bug in the input design shows as question 2 only (accbug2).
class ls_design_bug_test extends lanesim_base_test;
  `uvm_component_utils(ls_design_bug_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_design_bug_vseq::type_id::create("vseq");
  endfunction
endclass

// J9: the whole coverage model in one simulation; fails below 100 %.
class ls_closure_test extends lanesim_base_test;
  `uvm_component_utils(ls_closure_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void set_knobs();
    need_full_cov = 1'b1;
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_closure_vseq::type_id::create("vseq");
  endfunction
endclass

// J10: a trap shows on fault (run with +FW=build/fw/ls_fault.hex).
class ls_fault_test extends lanesim_base_test;
  `uvm_component_utils(ls_fault_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_fault_vseq::type_id::create("vseq");
  endfunction
endclass

// make perf: clocks per simulated cycle with the cpu as the controller (lanesim_perf).
class ls_perf_test extends lanesim_base_test;
  `uvm_component_utils(ls_perf_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_perf_vseq::type_id::create("vseq");
  endfunction
endclass

// J11: a real tile raises error: code 3 at step 1, that tile in error; then the good image,
// compared. +ERR_FIRST_TILE=n: start at tile n (make ls-regress gives mac4 3).
class ls_tile_error_test extends lanesim_base_test;
  `uvm_component_utils(ls_tile_error_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function lanesim_vseq_base make_vseq();
    lanesim_error_tile_vseq vs = lanesim_error_tile_vseq::type_id::create("vseq");
    int unsigned            v;
    if ($value$plusargs("ERR_FIRST_TILE=%d", v)) vs.first_tile = v;
    return vs;
  endfunction
endclass

// J12: hostlink_regs answers at every address from 0x8000_0000 up, its registers every 32 bytes
// (run with +FW=build/fw/ls_mirror.hex).
class ls_mirror_test extends lanesim_base_test;
  `uvm_component_utils(ls_mirror_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_mirror_vseq::type_id::create("vseq");
  endfunction
endclass

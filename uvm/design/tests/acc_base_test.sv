// Tests
class acc_base_test extends lanes_base_test;
  `uvm_component_utils(acc_base_test)
  acc_coverage cov;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    cov = acc_coverage::type_id::create("cov", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    env.rmon.ap.connect(cov.analysis_export);
  endfunction

  // The 8 lane tests, by number.
  function lane_stim stim_by_index(int k);
    case (k % 8)
      0: begin acc_random_stim   s = new(); return s; end
      1: begin acc_overflow_stim s = new(); return s; end
      2: begin acc_hold_stim     s = new(); return s; end
      3: begin acc_reset_stim    s = new(); return s; end
      4: begin acc_count_stim    s = new(); return s; end
      5: begin acc_walk_stim     s = new(); return s; end
      6: begin acc_max_stim      s = new(); return s; end
      default: begin acc_idle_stim s = new(); return s; end
    endcase
  endfunction
endclass

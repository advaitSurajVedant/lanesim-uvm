// acc_tests_pkg: stimulus, coverage and tests for the accumulator (designs/acc).
//
// A "lane test" is a stimulus pattern for one lane. A UVM test fills all 64 lanes with lane
// tests, so one run of the tile is a batch of 64 tests. acc_mixed_test runs 8 different lane
// tests on 8 lanes each.
package acc_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import design_map_pkg::*;
  import lanes_uvm_pkg::*;

  // ==========================================================================================
  // Lane tests. Each picks rst, en and in for one cycle; acc_stim packs them for the tile.
  // ==========================================================================================
  virtual class acc_stim extends lane_stim;
    function new(string name = "acc_stim");
      super.new(name);
    endfunction

    pure virtual function void choose(int unsigned cycle, output bit rst, output bit en,
                                      output bit [3:0] in);

    function in_vec_t next(int unsigned cycle);
      bit rst, en;
      bit [3:0] in;
      in_vec_t v = '0;
      choose(cycle, rst, en, in);
      if (cycle == 0) rst = 1'b1;            // every lane test starts with a reset
      v[IN_rst_LSB]      = rst;
      v[IN_en_LSB]       = en;
      v[IN_in_LSB +: 4]  = in;
      return v;
    endfunction
  endclass

  // Random everything: the default workload.
  class acc_random_stim extends acc_stim;
    function new(string name = "random"); super.new(name); kind = "random"; endfunction
    function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
      rst = chance(3);
      en  = chance(70);
      in  = 4'(rand32());
    endfunction
  endclass

  // Big inputs, almost always enabled: carries out nearly every cycle.
  class acc_overflow_stim extends acc_stim;
    function new(string name = "overflow"); super.new(name); kind = "overflow"; endfunction
    function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
      rst = chance(1);
      en  = chance(95);
      in  = 4'(8 + rand32() % 8);
    endfunction
  endclass

  // Mostly disabled: sum must hold its value while inputs keep changing.
  class acc_hold_stim extends acc_stim;
    function new(string name = "hold"); super.new(name); kind = "hold"; endfunction
    function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
      rst = chance(2);
      en  = chance(25);
      in  = 4'(rand32());
    endfunction
  endclass

  // Frequent resets, with en both 0 and 1 while resetting.
  class acc_reset_stim extends acc_stim;
    function new(string name = "reset"); super.new(name); kind = "reset"; endfunction
    function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
      rst = chance(35);
      en  = chance(50);
      in  = 4'(rand32());
    endfunction
  endclass

  // Directed: add 1 every cycle, so sum counts 0, 1, ... 15, 0 and carries once every 16.
  class acc_count_stim extends acc_stim;
    function new(string name = "count"); super.new(name); kind = "count"; endfunction
    function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
      rst = 1'b0;
      en  = 1'b1;
      in  = 4'd1;
    endfunction
  endclass

  // Directed: walking one on in (1, 2, 4, 8), reset every 20 cycles.
  class acc_walk_stim extends acc_stim;
    function new(string name = "walk"); super.new(name); kind = "walk"; endfunction
    function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
      rst = (cycle % 20 == 0);
      en  = 1'b1;
      in  = 4'(1 << (cycle % 4));
    endfunction
  endclass

  // Directed: in = 15 every cycle, the largest input (sum goes down by 1 each time).
  class acc_max_stim extends acc_stim;
    function new(string name = "max"); super.new(name); kind = "max"; endfunction
    function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
      rst = 1'b0;
      en  = 1'b1;
      in  = 4'd15;
    endfunction
  endclass

  // Directed: never enabled after the first reset: sum must stay 0 whatever in does.
  class acc_idle_stim extends acc_stim;
    function new(string name = "idle"); super.new(name); kind = "idle"; endfunction
    function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
      rst = 1'b0;
      en  = 1'b0;
      in  = 4'(rand32());
    endfunction
  endclass

  // ==========================================================================================
  // Coverage: counts what the stimulus actually exercised (simple counters work in every
  // simulator, including Verilator, which does not run covergroups).
  // ==========================================================================================
  class acc_coverage extends uvm_subscriber #(cycle_result);
    `uvm_component_utils(acc_coverage)
    int unsigned resets, resets_while_disabled, adds, holds, overflows, zero_sums;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void write(cycle_result t);
      for (int i = 0; i < LANES; i++) begin
        bit rst, en, carry;
        bit [3:0] sum;
        rst   = t.in_vec[i][IN_rst_LSB];
        en    = t.in_vec[i][IN_en_LSB];
        carry = t.out_vec[i][OUT_carry_LSB];
        sum   = t.out_vec[i][OUT_sum_LSB +: 4];
        if (rst) resets++;
        if (rst && !en) resets_while_disabled++;
        if (!rst && en) adds++;
        if (!rst && !en) holds++;
        if (!rst && en && carry) overflows++;
        if (t.known[i][OUT_sum_LSB +: 4] == 4'hf && sum == 4'd0) zero_sums++;
      end
    endfunction

    function void report_phase(uvm_phase phase);
      `uvm_info("COVERAGE", $sformatf({"\n",
        "  resets                 %0d\n",
        "  resets with en = 0     %0d\n",
        "  enabled adds           %0d\n",
        "  holds (en = 0)         %0d\n",
        "  adds that overflowed   %0d\n",
        "  cycles with sum = 0    %0d"},
        resets, resets_while_disabled, adds, holds, overflows, zero_sums), UVM_NONE)
    endfunction
  endclass

  // ==========================================================================================
  // Tests
  // ==========================================================================================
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

  // Is it alive? Every lane counts up by 1 for 40 cycles.
  class acc_smoke_test extends acc_base_test;
    `uvm_component_utils(acc_smoke_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      n_cycles = 40;
    endfunction
    function lane_stim make_stim(int lane);
      acc_count_stim s = new();
      return s;
    endfunction
  endclass

  // 64 random tests with different seeds.
  class acc_random_test extends acc_base_test;
    `uvm_component_utils(acc_random_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      n_cycles = 500;
    endfunction
    function lane_stim make_stim(int lane);
      acc_random_stim s = new();
      return s;
    endfunction
  endclass

  // The batch: 8 different lane tests x 8 lanes each, all in one run.
  class acc_mixed_test extends acc_base_test;
    `uvm_component_utils(acc_mixed_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      n_cycles = 300;
    endfunction
    function lane_stim make_stim(int lane);
      return stim_by_index(lane / 8);
    endfunction
  endclass

  // Edge cases: overflow, in = 15, walking ones, never enabled.
  class acc_corner_test extends acc_base_test;
    `uvm_component_utils(acc_corner_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      n_cycles = 200;
    endfunction
    function lane_stim make_stim(int lane);
      case (lane % 4)
        0: return stim_by_index(1);   // overflow
        1: return stim_by_index(6);   // max
        2: return stim_by_index(5);   // walk
        default: return stim_by_index(7);   // idle
      endcase
    endfunction
  endclass

  // Resets and holds: frequent resets (with en = 0 and 1) mixed with long holds.
  class acc_reset_test extends acc_base_test;
    `uvm_component_utils(acc_reset_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
      n_cycles = 300;
    endfunction
    function lane_stim make_stim(int lane);
      return stim_by_index(lane % 2 == 0 ? 3 : 2);   // reset, hold, reset, hold, ...
    endfunction
  endclass

endpackage

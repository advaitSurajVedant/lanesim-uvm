// Scoreboard: tile vs reference, and the design's own fail* checks, lane by lane
class lanes_scoreboard extends uvm_component;
  `uvm_component_utils(lanes_scoreboard)
  uvm_tlm_analysis_fifo #(cycle_result) tile_fifo;
  uvm_tlm_analysis_fifo #(cycle_result) ref_fifo;

  lane_stim    stims [LANES];        // set by the test: names lanes in the report
  int unsigned mismatches [LANES];   // tile != reference RTL
  int unsigned check_fails [LANES];  // a fail* output was 1
  int unsigned first_bad_cycle [LANES];   // 1 + the first cycle that went wrong; 0 = none
  int unsigned cycles_checked = 0;
  int unsigned bits_compared = 0;
  int unsigned bits_unknown = 0;
  int unsigned max_messages = 20;
  int unsigned messages = 0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    tile_fifo = new("tile_fifo", this);
    ref_fifo  = new("ref_fifo", this);
  endfunction

  function string lane_kind(int i);
    return (stims[i] == null) ? "?" : stims[i].kind;
  endfunction

  task run_phase(uvm_phase phase);
    cycle_result tr, rr;
    forever begin
      tile_fifo.get(tr);
      ref_fifo.get(rr);
      compare(tr, rr);
    end
  endtask

  function void compare(cycle_result tr, cycle_result rr);
    cycles_checked++;
    for (int i = 0; i < LANES; i++) begin
      bit lane_bad = 1'b0;
      for (int k = 0; k < N_OUT; k++) begin
        if (!rr.known[i][k]) begin
          bits_unknown++;
          continue;
        end
        bits_compared++;
        if (tr.out_vec[i][k] != rr.out_vec[i][k]) begin
          mismatches[i]++;
          lane_bad = 1'b1;
          if (messages++ < max_messages)
            `uvm_error("MISMATCH", $sformatf(
              "cycle %0d lane %0d (%s): %s is %0b on the tile but %0b in the reference RTL",
              tr.cycle, i, lane_kind(i), out_bit_name(k), tr.out_vec[i][k], rr.out_vec[i][k]))
        end
        if (out_bit_is_check(k) && tr.out_vec[i][k]) begin
          check_fails[i]++;
          lane_bad = 1'b1;
          if (messages++ < max_messages)
            `uvm_error("CHECK", $sformatf(
              "cycle %0d lane %0d (%s): %s = 1, a check inside the design failed",
              tr.cycle, i, lane_kind(i), out_bit_name(k)))
        end
      end
      if (lane_bad && first_bad_cycle[i] == 0) first_bad_cycle[i] = tr.cycle + 1;
    end
  endfunction

  function void report_phase(uvm_phase phase);
    int unsigned passed = 0;
    string failed_lanes = "";
    for (int i = 0; i < LANES; i++) begin
      if (mismatches[i] == 0 && check_fails[i] == 0) passed++;
      else failed_lanes = {failed_lanes, $sformatf(" %0d(%s@%0d)", i, lane_kind(i),
                                                   first_bad_cycle[i] - 1)};
    end
    `uvm_info("SCOREBOARD", $sformatf({"\n",
      "  design            %s\n",
      "  simulated cycles  %0d, on %0d lanes at once\n",
      "  bits compared     %0d tile vs reference RTL (%0d skipped: X in the reference)\n",
      "  mismatches        %0d   <- tile or compiler bugs\n",
      "  check failures    %0d   <- bugs in the design, caught by its fail* outputs\n",
      "  lanes passed      %0d / %0d%s"},
      DESIGN_TOP, cycles_checked, LANES, bits_compared, bits_unknown,
      sum(mismatches), sum(check_fails), passed, LANES,
      failed_lanes == "" ? "" :
        {"\n  failing lanes     lane(lane test@first bad cycle):", failed_lanes}), UVM_NONE)
    if (cycles_checked == 0) `uvm_error("SCOREBOARD", "no cycles were checked")
  endfunction

  function int unsigned sum(int unsigned a [LANES]);
    int unsigned s = 0;
    for (int i = 0; i < LANES; i++) s += a[i];
    return s;
  endfunction
endclass

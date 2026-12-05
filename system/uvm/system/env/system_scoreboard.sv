// Scoreboard: the tile's design-level scoreboard (lanes_scoreboard: the design's output rows
// against 64 copies of its RTL, and its fail* checks), plus the link-level checks of the
// controller: every RUN result, every READ of a scratch row or of a missing tile, every result
// lost or extra. Its report prints the lines tools/regress.py reads; mismatches counts both kinds.
class system_scoreboard extends lanes_scoreboard;
  `uvm_component_utils(system_scoreboard)
  uvm_analysis_imp_sys_link #(system_link_item, system_scoreboard) link_imp;

  int unsigned link_checked = 0, runs_checked = 0, link_bad = 0, link_lost = 0, link_extra = 0;
  int unsigned link_messages = 0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    link_imp = new("link_imp", this);
  endfunction

  function void write_sys_link(system_link_item t);
    string msg = "";
    case (t.kind)
      LINK_CHECK: begin
        link_checked++;
        if (t.is_run) runs_checked++;
        if (t.got !== t.want) begin
          link_bad++;
          msg = $sformatf("%s: result %h, expected %h", t.what, t.got, t.want);
        end
      end
      LINK_LOST: begin
        link_lost++;
        msg = $sformatf("%s: its result never came", t.what);
      end
      default: begin
        link_extra++;
        msg = $sformatf("a result %h that no command asked for", t.got);
      end
    endcase
    if (msg != "" && link_messages++ < max_messages) `uvm_error("LINK", msg)
  endfunction

  function void report_phase(uvm_phase phase);
    int unsigned passed = 0, design_mism = sum(mismatches);
    int unsigned link_mism = link_bad + link_lost + link_extra;
    string failed_lanes = "";
    for (int i = 0; i < LANES; i++) begin
      if (mismatches[i] == 0 && check_fails[i] == 0) passed++;
      else failed_lanes = {failed_lanes, $sformatf(" %0d(%s@%0d)", i, lane_kind(i), first_bad_cycle[i] - 1)};
    end
    `uvm_info("SCOREBOARD", $sformatf({"\n",
      "  design            %s on %0d tiles, through the hostlink\n",
      "  simulated cycles  %0d, on %0d lanes at once\n",
      "  bits compared     %0d design vs reference RTL (%0d skipped: X in the reference)\n",
      "  link results      %0d checked (%0d of them RUN results): %0d wrong, %0d lost, %0d extra\n",
      "  mismatches        %0d   <- %0d design bits + %0d link results\n",
      "  check failures    %0d   <- bugs in the design, caught by its fail* outputs\n",
      "  lanes passed      %0d / %0d%s"},
      DESIGN_TOP, TILES, cycles_checked, LANES, bits_compared, bits_unknown,
      link_checked, runs_checked, link_bad, link_lost, link_extra,
      design_mism + link_mism, design_mism, link_mism, sum(check_fails), passed, LANES,
      failed_lanes == "" ? "" :
        {"\n  failing lanes     lane(lane test@first bad cycle):", failed_lanes}), UVM_NONE)
    if (cycles_checked == 0) `uvm_error("SCOREBOARD", "no cycles were checked")
    if (runs_checked == 0)   `uvm_error("SCOREBOARD", "no RUN result was checked")
  endfunction
endclass

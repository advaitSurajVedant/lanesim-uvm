// Scoreboard: the tile's design-level scoreboard (lanes_scoreboard: the design's output rows
// against 64 copies of its RTL, and its fail* checks), plus the link-level checks of the
// controller: every RUN result, every READ of a scratch row or of a missing tile, every result
// lost or extra. And the tiles that raised error: between two resets, the tiles the tile-error
// monitor saw raise error must be the tiles the controller's model names (LINK_TILES), and each
// must have raised it while the cluster was busy. Its report prints the lines tools/regress.py
// reads; mismatches counts the design bits and every wrong link result or tile set.
class system_scoreboard extends lanes_scoreboard;
  `uvm_component_utils(system_scoreboard)
  uvm_analysis_imp_sys_link #(system_link_item, system_scoreboard) link_imp;
  uvm_analysis_imp_sys_tile #(system_tile_obs, system_scoreboard)  tile_imp;

  int unsigned link_checked = 0, runs_checked = 0, link_bad = 0, link_lost = 0, link_extra = 0;
  int unsigned link_messages = 0;
  int unsigned tiles_checked = 0, tile_errors = 0, tiles_bad = 0;
  logic [MAX_TILES-1:0] tiles_got = '0;                    // tiles seen raising error since the last reset
  logic [MAX_TILES-1:0] tiles_want [$];                    // from the controller, one per reset

  function new(string name, uvm_component parent);
    super.new(name, parent);
    link_imp = new("link_imp", this);
    tile_imp = new("tile_imp", this);
  endfunction

  function void bad_tiles(string msg);
    tiles_bad++;
    if (link_messages++ < max_messages) `uvm_error("TILE_ERROR", msg)
  endfunction

  // The tiles seen since the last reset against the controller's model.
  function void compare_tiles(string when);
    logic [MAX_TILES-1:0] want = tiles_want.size() > 0 ? tiles_want.pop_front() : '0;
    tiles_checked++;
    if (tiles_got !== want)
      bad_tiles($sformatf("%s: tiles that raised error %b, expected %b (bit k = tile k)", when, tiles_got, want));
    tiles_got = '0;
  endfunction

  function void write_sys_tile(system_tile_obs o);
    if (o.rst_edge) begin
      compare_tiles("at a reset");
      return;
    end
    tile_errors++;
    tiles_got[o.tile] = 1'b1;
    if (!o.in_run) bad_tiles($sformatf("tile %0d raised error while the cluster was not running", o.tile));
  endfunction

  function void write_sys_link(system_link_item t);
    string msg = "";
    case (t.kind)
      LINK_TILES: begin
        tiles_want.push_back(t.want[MAX_TILES-1:0]);
        return;
      end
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
    int unsigned link_mism;
    string failed_lanes = "";
    compare_tiles("at the end");
    link_mism = link_bad + link_lost + link_extra + tiles_bad;
    for (int i = 0; i < LANES; i++) begin
      if (mismatches[i] == 0 && check_fails[i] == 0) passed++;
      else failed_lanes = {failed_lanes, $sformatf(" %0d(%s@%0d)", i, lane_kind(i), first_bad_cycle[i] - 1)};
    end
    `uvm_info("SCOREBOARD", $sformatf({"\n",
      "  design            %s on %0d tiles, through the hostlink\n",
      "  simulated cycles  %0d, on %0d lanes at once\n",
      "  bits compared     %0d design vs reference RTL (%0d skipped: X in the reference)\n",
      "  link results      %0d checked (%0d of them RUN results): %0d wrong, %0d lost, %0d extra\n",
      "  tile errors       %0d raised; tiles compared at %0d resets and the end: %0d wrong\n",
      "  mismatches        %0d   <- %0d design bits + %0d link results and tile sets\n",
      "  check failures    %0d   <- bugs in the design, caught by its fail* outputs\n",
      "  lanes passed      %0d / %0d%s"},
      DESIGN_TOP, TILES, cycles_checked, LANES, bits_compared, bits_unknown,
      link_checked, runs_checked, link_bad, link_lost, link_extra,
      tile_errors, tiles_checked - 1, tiles_bad,
      design_mism + link_mism, design_mism, link_mism, sum(check_fails), passed, LANES,
      failed_lanes == "" ? "" :
        {"\n  failing lanes     lane(lane test@first bad cycle):", failed_lanes}), UVM_NONE)
    if (cycles_checked == 0) `uvm_error("SCOREBOARD", "no cycles were checked")
    if (runs_checked == 0)   `uvm_error("SCOREBOARD", "no RUN result was checked")
  endfunction
endclass

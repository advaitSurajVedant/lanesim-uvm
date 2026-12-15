// Scoreboard: the cluster against rows_model. Every row read, whether a read is answered, the
// error flag, the cycle count and the length of every run. With the tile side watched
// (tile_side, set by rows_env when the tile responder is on): every program word a tile takes
// must be a LOAD_PROG the cluster took for that tile, in the same clock, with its address and
// word; every first flip-flop row a tile sees must change exactly in the clock after a
// LOAD_FF_BASE for that tile with a new value, to that value, and to 0 only by a reset.
class rows_scoreboard extends uvm_component;
  `uvm_component_utils(rows_scoreboard)
  uvm_tlm_analysis_fifo #(cluster_obs) fifo;
  uvm_tlm_analysis_fifo #(cluster_obs) tile_fifo;   // from cluster_tile_monitor
  bit          tile_side = 1'b0;
  cluster_obs  exp_prog[$], got_prog[$], exp_ff[$], got_ff[$];
  logic [AW-1:0] ff_now [TILES];        // each tile's first flip-flop row, from the load port
  int unsigned loads_seen = 0, loads_bad = 0;
  uvm_analysis_port #(rows_info)       info_ap;

  rows_model   model;
  int unsigned runs = 0, reads = 0, rows_bad = 0, status_bad = 0, timing_bad = 0;
  longint unsigned clocks = 0;
  bit          bad_lane [LANES];
  int unsigned messages = 0, max_messages = 20;
  string       set_name = "";            // set by the sequence, for messages

  function new(string name, uvm_component parent);
    super.new(name, parent);
    fifo    = new("fifo", this);
    tile_fifo = new("tile_fifo", this);
    foreach (ff_now[k]) ff_now[k] = '0;
    info_ap = new("info_ap", this);
    model   = new();
    foreach (bad_lane[i]) bad_lane[i] = 1'b0;
  endfunction

  task run_phase(uvm_phase phase);
    fork
      forever begin
        cluster_obs o;
        fifo.get(o);
        check(o);
      end
      forever begin
        cluster_obs o;
        tile_fifo.get(o);
        if (o.kind == O_TILE_PROG) got_prog.push_back(o);
        else                       got_ff.push_back(o);
        match_loads();
      end
    join
  endtask

  // The load port's side of the tile-side check: what each tile must see, and when.
  function void expect_load(cluster_obs o);
    int k = int'(o.tile);
    if (!tile_side || k >= TILES) return;
    if (o.sel == LOAD_PROG) begin
      exp_prog.push_back(o);
    end else if (o.sel == LOAD_FF_BASE) begin
      loads_seen++;                     // compared here when the value does not change
      if (o.word[AW-1:0] !== ff_now[k]) begin
        cluster_obs e = cluster_obs::type_id::create("exp");
        e.kind = O_TILE_FF;
        e.at   = o.at + 1;
        e.tile = o.tile;
        e.addr = o.word[AW-1:0];
        exp_ff.push_back(e);
        loads_seen--;                   // compared in match_loads
      end
      ff_now[k] = o.word[AW-1:0];
    end
    match_loads();
  endfunction

  function void load_wrong(string what, cluster_obs want, cluster_obs got);
    loads_bad++;
    if (want == null)
      err("LOAD", $sformatf("%s: tile %0d took %s at clock %0d that no load gave it", set_name, got.tile,
                            what, got.at));
    else if (got == null)
      err("LOAD", $sformatf("%s: tile %0d never took %s loaded at clock %0d", set_name, want.tile, what,
                            want.at));
    else
      err("LOAD", $sformatf("%s: %s: tile %0d address %0d %h at clock %0d; the load port gave tile %0d address %0d %h at clock %0d",
                            set_name, what, got.tile, got.addr, got.word, got.at, want.tile, want.addr,
                            want.word, want.at));
  endfunction

  // Pairs the two sides in order. A program word reaches its tile in the clock of the load; a
  // first flip-flop row in the clock after it.
  function void match_loads();
    while (exp_prog.size() > 0 && got_prog.size() > 0) begin
      cluster_obs e = exp_prog.pop_front(), g = got_prog.pop_front();
      loads_seen++;
      if (g.at != e.at || g.tile != e.tile || g.addr !== e.addr || g.word !== LW'(e.word[IW-1:0]))
        load_wrong("a program word", e, g);
    end
    while (exp_ff.size() > 0 && got_ff.size() > 0) begin
      cluster_obs e = exp_ff.pop_front(), g = got_ff.pop_front();
      loads_seen++;
      if (g.at != e.at || g.tile != e.tile || g.addr !== e.addr)
        load_wrong("a first flip-flop row", e, g);
    end
  endfunction

  // A reset: first flip-flop rows go to 0 in it (not reported by the tile monitor); a change
  // due in it is lost.
  function void reset_loads(longint unsigned at);
    foreach (ff_now[k]) ff_now[k] = '0;
    for (int i = exp_ff.size() - 1; i >= 0; i--) if (exp_ff[i].at >= at) exp_ff.delete(i);
  endfunction

  function void check_phase(uvm_phase phase);
    match_loads();
    foreach (exp_prog[i]) load_wrong("a program word", exp_prog[i], null);
    foreach (got_prog[i]) load_wrong("a program word", null, got_prog[i]);
    foreach (exp_ff[i])   load_wrong("a first flip-flop row", exp_ff[i], null);
    foreach (got_ff[i])   load_wrong("a first flip-flop row", null, got_ff[i]);
  endfunction

  function void err(string id, string msg);
    if (messages++ < max_messages) `uvm_error(id, msg)
  endfunction

  function void check(cluster_obs o);
    rows_model m = model;
    m.info = rows_info::type_id::create("info");
    m.info.kind = o.kind;
    m.info.tile = tile_ok_or_bad(o.tile);
    case (o.kind)
      O_RESET: begin
        m.reset();
        reset_loads(o.at);
      end
      O_LOAD: begin
        m.info.sel = o.sel;
        m.load(o.sel, o.tile, o.addr, o.word, o.entry);
        expect_load(o);
      end
      O_ROW_WRITE: m.write(o.tile, o.field, o.value);
      O_ROW_READ: begin
        row_val_t want;
        bit       answer = m.read(o.tile, o.field, want);
        reads++;
        if (o.answered != answer) begin
          rows_bad++;
          err("ANSWER", $sformatf("%s: a read of tile %0d row %0d%s was %s, it must %s", set_name,
                                  o.tile, o.field.addr, o.field.nb ? "n" : "",
                                  o.answered ? "answered" : $sformatf("not answered %0d clocks later", HOST_RD_LAT),
                                  answer ? $sformatf("be answered %0d clocks later", HOST_RD_LAT) : "not be answered"));
        end else if (answer && o.value !== want && !$isunknown(want)) begin
          row_val_t diff = o.value ^ want;
          rows_bad++;
          for (int i = 0; i < LANES; i++) if (diff[i] !== 1'b0) bad_lane[i] = 1'b1;
          err("MISMATCH", $sformatf("%s, run %0d: tile %0d row %0d%s is %h, the model says %h",
                                    set_name, runs, o.tile, o.field.addr, o.field.nb ? "n" : "",
                                    o.value, want));
        end
      end
      O_RUN: begin
        int unsigned want = m.run();
        runs++;
        clocks += o.clocks;
        m.info.clocks = o.clocks;
        if (o.error !== m.error || o.cycles != m.cycles) begin
          status_bad++;
          err("STATUS", $sformatf("%s: after run %0d error = %0b, cycles = %0d; the model says %0b, %0d",
                                  set_name, runs, o.error, o.cycles, m.error, m.cycles));
        end
        if (o.clocks != want) begin
          timing_bad++;
          err("TIMING", $sformatf("%s: run %0d was busy for %0d clocks; L + 9 + X + S + C = %0d (X = %0d, S = %0d)",
                                  set_name, runs, o.clocks, want, m.info.x_len, m.info.stalls));
        end
      end
    endcase
    info_ap.write(m.info);
  endfunction

  function int unsigned tile_ok_or_bad(tile_t k);
    return (int'(k) < TILES) ? int'(k) : TILES;
  endfunction

  function void report_phase(uvm_phase phase);
    int unsigned lanes_ok = 0;
    foreach (bad_lane[i]) if (!bad_lane[i]) lanes_ok++;
    `uvm_info("SCOREBOARD", $sformatf({"\n",
      "  tiles              %0d\n",
      "  runs               %0d\n",
      "  rows read          %0d\n",
      "  rows wrong         %0d   <- rows that differ from the model, or reads answered wrongly\n",
      "  status wrong       %0d   <- error flag or cycle count differs from the model\n",
      "  timing wrong       %0d   <- runs not busy for L + 9 + X + S + C clocks\n",
      "  tile loads         %0d   <- program words and first flip-flop rows compared on the tile side\n",
      "  tile loads wrong   %0d   <- a tile took a load word or row other than the load port gave it\n",
      "  clocks per run     %0.1f\n",
      "  simulated cycles   %0d\n",
      "  mismatches         %0d   <- rows wrong + status wrong + timing wrong + tile loads wrong\n",
      "  lanes passed       %0d / %0d"},
      TILES, runs, reads, rows_bad, status_bad, timing_bad, loads_seen, loads_bad,
      runs == 0 ? 0.0 : real'(clocks) / real'(runs), runs,
      rows_bad + status_bad + timing_bad + loads_bad, lanes_ok, LANES), UVM_NONE)
    `uvm_info("SCOREBOARD", $sformatf("by check, wrong of compared: rows %0d/%0d, status %0d/%0d, timing %0d/%0d, tile loads %0d/%0d",
                                      rows_bad, reads, status_bad, runs, timing_bad, runs, loads_bad, loads_seen), UVM_NONE)
    if (tile_side && loads_seen == 0) `uvm_error("SCOREBOARD", "no tile loads were compared")
    if (runs == 0) `uvm_error("SCOREBOARD", "no runs were checked")
  endfunction
endclass

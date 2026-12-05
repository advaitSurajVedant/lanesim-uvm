// Scoreboard: the cluster against rows_model. Every row read, whether a read is answered, the
// error flag, the cycle count and the length of every run.
class rows_scoreboard extends uvm_component;
  `uvm_component_utils(rows_scoreboard)
  uvm_tlm_analysis_fifo #(cluster_obs) fifo;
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
    info_ap = new("info_ap", this);
    model   = new();
    foreach (bad_lane[i]) bad_lane[i] = 1'b0;
  endfunction

  task run_phase(uvm_phase phase);
    forever begin
      cluster_obs o;
      fifo.get(o);
      check(o);
    end
  endtask

  function void err(string id, string msg);
    if (messages++ < max_messages) `uvm_error(id, msg)
  endfunction

  function void check(cluster_obs o);
    rows_model m = model;
    m.info = rows_info::type_id::create("info");
    m.info.kind = o.kind;
    m.info.tile = tile_ok_or_bad(o.tile);
    case (o.kind)
      O_RESET: m.reset();
      O_LOAD: begin
        m.info.sel = o.sel;
        m.load(o.sel, o.tile, o.addr, o.word);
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
      "  clocks per run     %0.1f\n",
      "  simulated cycles   %0d\n",
      "  mismatches         %0d   <- rows wrong + status wrong + timing wrong\n",
      "  lanes passed       %0d / %0d"},
      TILES, runs, reads, rows_bad, status_bad, timing_bad,
      runs == 0 ? 0.0 : real'(clocks) / real'(runs), runs,
      rows_bad + status_bad + timing_bad, lanes_ok, LANES), UVM_NONE)
    if (runs == 0) `uvm_error("SCOREBOARD", "no runs were checked")
  endfunction
endclass

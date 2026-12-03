// Scoreboard: each tile against its own copy of the model
class isa_scoreboard extends uvm_component;
  `uvm_component_utils(isa_scoreboard)
  uvm_tlm_analysis_fifo #(host_obs) fifo_v0;
  uvm_tlm_analysis_fifo #(host_obs) fifo_v1;

  isa_model    model [string];
  int unsigned runs [string], reads [string], mismatches [string], status_bad [string];
  longint unsigned clocks [string], executed [string];
  bit          bad_lane [LANES];
  int unsigned messages = 0, max_messages = 20;
  string       prog_name = "";            // set by the sequence, for messages

  function new(string name, uvm_component parent);
    super.new(name, parent);
    fifo_v0 = new("fifo_v0", this);
    fifo_v1 = new("fifo_v1", this);
    foreach (bad_lane[i]) bad_lane[i] = 1'b0;
  endfunction

  function void start_of_simulation_phase(uvm_phase phase);
    string tiles [2] = '{"v0", g_dut};
    foreach (tiles[k]) begin
      model[tiles[k]]      = new();
      if (tiles[k] != "v0") model[tiles[k]].banks = g_banks;
      runs[tiles[k]]       = 0;
      reads[tiles[k]]      = 0;
      mismatches[tiles[k]] = 0;
      status_bad[tiles[k]] = 0;
      clocks[tiles[k]]     = 0;
      executed[tiles[k]]   = 0;
    end
  endfunction

  task run_phase(uvm_phase phase);
    fork
      forever begin host_obs o; fifo_v0.get(o); check(o); end
      forever begin host_obs o; fifo_v1.get(o); check(o); end
    join
  endtask

  function void err(string id, string msg);
    if (messages++ < max_messages) `uvm_error(id, msg)
  endfunction

  function void check(host_obs o);
    isa_model m = model[o.tile];
    case (o.kind)
      O_PROG_WRITE: m.prog[o.addr] = o.word;
      O_ROW_WRITE:  m.rows[m.phys(o.field, o.ff_base)] = o.value;
      O_RUN: begin
        int unsigned n = m.run(o.ff_base);
        runs[o.tile]++;
        clocks[o.tile]   += o.clocks;
        executed[o.tile] += n;
        if (o.error !== m.error || o.cycles != m.cycles) begin
          status_bad[o.tile]++;
          err("STATUS", $sformatf("%s, %s: after the run error = %0b, cycles = %0d; the model says %0b, %0d",
                                  o.tile, prog_name, o.error, o.cycles, m.error, m.cycles));
        end
      end
      O_ROW_READ: begin
        row_val_t want = m.rows[m.phys(o.field, o.ff_base)];
        reads[o.tile]++;
        if (o.value !== want && !$isunknown(want)) begin
          row_val_t diff = o.value ^ want;
          mismatches[o.tile]++;
          for (int i = 0; i < LANES; i++) if (diff[i] !== 1'b0) bad_lane[i] = 1'b1;
          err("MISMATCH", $sformatf("%s, %s, run %0d: row %0d%s (physical %0d, bank %0b) is %h, the model says %h",
                                    o.tile, prog_name, runs[o.tile], o.field.addr, o.field.nb ? "n" : "",
                                    m.phys(o.field, o.ff_base), m.bank, o.value, want));
        end
      end
    endcase
  endfunction

  function void report_phase(uvm_phase phase);
    int unsigned lanes_ok = 0;
    foreach (bad_lane[i]) if (!bad_lane[i]) lanes_ok++;
    `uvm_info("SCOREBOARD", $sformatf({"\n",
      "  tile  runs   rows read   mismatches  status   clocks/instruction\n",
      "  v0  %6d  %10d  %11d  %6d   %0.3f\n",
      "  %s  %6d  %10d  %11d  %6d   %0.3f\n",
      "  simulated cycles  %0d\n",
      "  mismatches        %0d   <- rows that differ from the model, both tiles\n",
      "  lanes passed      %0d / %0d"},
      runs["v0"], reads["v0"], mismatches["v0"], status_bad["v0"], ratio(clocks["v0"], executed["v0"]),
      g_dut, runs[g_dut], reads[g_dut], mismatches[g_dut], status_bad[g_dut], ratio(clocks[g_dut], executed[g_dut]),
      runs[g_dut], mismatches["v0"] + mismatches[g_dut] + status_bad["v0"] + status_bad[g_dut],
      lanes_ok, LANES), UVM_NONE)
    if (runs[g_dut] == 0) `uvm_error("SCOREBOARD", "no runs were checked")
    if (runs["v0"] != runs[g_dut] || reads["v0"] != reads[g_dut])
      `uvm_error("SCOREBOARD", "the two tiles did not see the same number of runs and reads")
  endfunction

  function real ratio(longint unsigned a, longint unsigned b);
    return b == 0 ? 0.0 : real'(a) / real'(b);
  endfunction
endclass

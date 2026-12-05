// Scoreboard: the tile against the instruction-set model
class isa_scoreboard extends uvm_component;
  `uvm_component_utils(isa_scoreboard)
  uvm_tlm_analysis_fifo #(host_obs) fifo;

  isa_model    model;
  int unsigned runs = 0, reads = 0, mismatches = 0, status_bad = 0, undefined = 0;
  longint unsigned clocks = 0, executed = 0;
  bit          bad_lane [LANES];
  int unsigned messages = 0, max_messages = 20;
  string       prog_name = "";            // set by the sequence, for messages

  function new(string name, uvm_component parent);
    super.new(name, parent);
    fifo  = new("fifo", this);
    model = new();
    foreach (bad_lane[i]) bad_lane[i] = 1'b0;
  endfunction

  task run_phase(uvm_phase phase);
    forever begin
      host_obs o;
      fifo.get(o);
      check(o);
    end
  endtask

  function void err(string id, string msg);
    if (messages++ < max_messages) `uvm_error(id, msg)
  endfunction

  function void check(host_obs o);
    isa_model m = model;
    case (o.kind)
      O_RESET:      m.reset();
      O_PROG_WRITE: m.prog[o.addr] = o.word;
      O_ROW_WRITE:  m.write_row(m.phys(o.field, o.ff_base), o.value);
      O_RUN: begin
        int unsigned n = m.run(o.ff_base);
        runs++;
        clocks   += o.clocks;
        executed += n;
        if (o.error !== m.error || o.cycles != m.cycles) begin
          status_bad++;
          err("STATUS", $sformatf("%s: after the run error = %0b, cycles = %0d; the model says %0b, %0d",
                                  prog_name, o.error, o.cycles, m.error, m.cycles));
        end
      end
      O_ROW_READ: begin
        row_val_t want = m.rows[m.phys(o.field, o.ff_base)];
        reads++;
        if (m.undef[m.phys(o.field, o.ff_base)]) undefined++;
        else if (o.value !== want) begin
          row_val_t diff = o.value ^ want;
          mismatches++;
          for (int i = 0; i < LANES; i++) if (diff[i] !== 1'b0) bad_lane[i] = 1'b1;
          err("MISMATCH", $sformatf("%s, run %0d: row %0d%s (physical %0d, bank %0b) is %h, the model says %h",
                                    prog_name, runs, o.field.addr, o.field.nb ? "n" : "",
                                    m.phys(o.field, o.ff_base), m.bank, o.value, want));
        end
      end
    endcase
  endfunction

  function void report_phase(uvm_phase phase);
    int unsigned lanes_ok = 0;
    foreach (bad_lane[i]) if (!bad_lane[i]) lanes_ok++;
    `uvm_info("SCOREBOARD", $sformatf({"\n",
      "  runs               %0d\n",
      "  rows read          %0d\n",
      "  rows undefined     %0d   <- not compared: the model has no value for them\n",
      "  rows wrong         %0d   <- rows that differ from the model\n",
      "  status wrong       %0d   <- error flag or cycle count differs from the model\n",
      "  clocks/instruction %0.3f\n",
      "  simulated cycles   %0d\n",
      "  mismatches         %0d   <- rows wrong + status wrong\n",
      "  lanes passed       %0d / %0d"},
      runs, reads, undefined, mismatches, status_bad, ratio(clocks, executed),
      runs, mismatches + status_bad, lanes_ok, LANES), UVM_NONE)
    if (runs == 0) `uvm_error("SCOREBOARD", "no runs were checked")
  endfunction

  function real ratio(longint unsigned a, longint unsigned b);
    return b == 0 ? 0.0 : real'(a) / real'(b);
  endfunction
endclass

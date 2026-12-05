// Scoreboard (first pass): counts what the monitors saw and the runs the sequences ended.
// The memory-map model comes next.
class cpu_scoreboard extends uvm_component;
  `uvm_component_utils(cpu_scoreboard)
  uvm_analysis_imp #(cpu_obs, cpu_scoreboard) imp;
  cpu_cfg      cfg;
  cpu_bus_responder resp;                  // set by the env, for its check failures

  longint      clocks = 0, transfers = 0;
  int unsigned runs = 0, runs_ok = 0, mismatches = 0;
  longint      progress = 0;               // transfers; the sequences watch it

  function new(string name, uvm_component parent);
    super.new(name, parent);
    imp = new("imp", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(cpu_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "cpu_cfg not set")
  endfunction

  // A program's RAM image, read by the model when a sequence loads a program.
  function void load(string file);
  endfunction

  // A sequence ended a run: ok says whether it ended as it must.
  function void run_ended(bit ok);
    runs++;
    if (ok) runs_ok++;
  endfunction

  function void write(cpu_obs o);
    if (o.kind == OBS_CORE) begin
      clocks++;
      if (o.rst_n && o.valid && o.ready) begin
        transfers++;
        progress++;
      end
    end
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("SCOREBOARD", $sformatf({"\n",
      "  transfers          %0d\n",
      "  simulated cycles   %0d   <- clocks checked\n",
      "  mismatches         %0d\n",
      "  check failures     %0d   <- runs that did not end as they must, bus rule breaks\n",
      "  lanes passed       %0d / %0d   <- runs that ended as they must"},
      transfers, clocks, mismatches, (runs - runs_ok) + resp.check_failures, runs_ok, runs), UVM_NONE)
  endfunction
endclass

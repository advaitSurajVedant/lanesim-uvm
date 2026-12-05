// Scoreboard, first pass: counts commands and results. A READ or a RUN must give one result; at
// the end every one must have come back. It does not check values or the cluster's ports yet.
class hostlink_scoreboard extends uvm_component;
  `uvm_component_utils(hostlink_scoreboard)
  uvm_analysis_imp #(hostlink_obs, hostlink_scoreboard) imp;
  hostlink_cfg           cfg;
  hostlink_cluster_model model;            // set by the env
  int unsigned     cmds = 0, results = 0, runs = 0, waiting = 0, extra = 0;
  longint unsigned progress = 0;           // commands and results; the watchdog reads it

  function new(string name, uvm_component parent);
    super.new(name, parent);
    imp = new("imp", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "hostlink_cfg not set")
  endfunction

  function int unsigned outstanding();
    return waiting;
  endfunction

  function void write(hostlink_obs o);
    case (o.kind)
      OBS_CMD: begin
        progress++;
        cmds++;
        if (o.c.op == CMD_RUN) runs++;
        if (o.c.op == CMD_RUN || o.c.op == CMD_READ) waiting++;
      end
      OBS_RSP: begin
        progress++;
        results++;
        if (waiting == 0) extra++;
        else waiting--;
      end
      default: ;
    endcase
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("SCOREBOARD", $sformatf({"\n",
      "  commands taken     %0d\n",
      "  results            %0d\n",
      "  simulated cycles   %0d   <- RUN commands\n",
      "  mismatches         %0d   <- results missing or extra\n",
      "  check failures     %0d   <- protocol breaks the cluster model saw"},
      cmds, results, runs, waiting + extra, model == null ? 0 : model.check_failures), UVM_NONE)
    if (waiting + extra > 0) `uvm_error("SCOREBOARD", "results are missing or extra")
    if (runs == 0) `uvm_error("SCOREBOARD", "no RUN was sent")
  endfunction
endclass

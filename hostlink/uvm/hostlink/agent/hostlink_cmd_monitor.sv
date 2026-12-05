// Command monitor: passive, on the host clock. Reports every command taken, how long cmd_valid
// waited for cmd_ready, the words in both FIFOs on every clock, and every reset with the words
// that were in the FIFOs when it came.
class hostlink_cmd_monitor extends uvm_monitor;
  `uvm_component_utils(hostlink_cmd_monitor)
  uvm_analysis_port #(hostlink_obs) ap;
  hostlink_cfg        cfg;
  virtual hostlink_if v;
  int                 last_cmdq = 0, last_rspq = 0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "hostlink_cfg not set")
    v = cfg.vif;
  endfunction

  function hostlink_obs make(obs_kind_e kind);
    hostlink_obs o = hostlink_obs::type_id::create("obs");
    o.kind = kind;
    o.t    = $realtime;
    return o;
  endfunction

  task run_phase(uvm_phase phase);
    fork
      watch_reset();
      watch_port();
    join
  endtask

  task watch_reset();
    forever begin
      hostlink_obs o;
      @(negedge v.rst_n);
      o = make(OBS_RESET);
      o.cmdq_words = last_cmdq;
      o.rspq_words = last_rspq;
      ap.write(o);
    end
  endtask

  task watch_port();
    int unsigned stall = 0;
    forever begin
      @(posedge v.host_clk);
      if (v.rst_n !== 1'b1) begin
        stall = 0;
        continue;
      end
      begin
        hostlink_obs o = make(OBS_LEVEL);
        o.cmdq_words = v.cmdq_words;
        o.rspq_words = v.rspq_words;
        last_cmdq    = v.cmdq_words;
        last_rspq    = v.rspq_words;
        ap.write(o);
      end
      if (v.cmd_valid === 1'b1 && v.cmd_ready === 1'b1) begin
        hostlink_obs o = make(OBS_CMD);
        o.c = v.cmd;
        ap.write(o);
      end
      if (v.cmd_valid === 1'b1 && v.cmd_ready !== 1'b1) stall++;
      else if (stall > 0) begin
        hostlink_obs o = make(OBS_CMD_STALL);
        o.len = stall;
        ap.write(o);
        stall = 0;
      end
    end
  endtask
endclass

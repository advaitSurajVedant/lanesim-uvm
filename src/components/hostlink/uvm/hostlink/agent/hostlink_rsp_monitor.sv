// Result monitor: passive, on the host clock. Reports every result taken, and how long a result
// waited while the host held rsp_ready low.
class hostlink_rsp_monitor extends uvm_monitor;
  `uvm_component_utils(hostlink_rsp_monitor)
  uvm_analysis_port #(hostlink_obs) ap;
  hostlink_cfg        cfg;
  virtual hostlink_if v;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "hostlink_cfg not set")
    v = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    int unsigned stall = 0;
    forever begin
      @(posedge v.host_clk);
      if (v.rst_n !== 1'b1) begin
        stall = 0;
        continue;
      end
      if (v.rsp_valid === 1'b1 && v.rsp_ready === 1'b1) begin
        hostlink_obs o = hostlink_obs::type_id::create("obs");
        o.kind  = OBS_RSP;
        o.t     = $realtime;
        o.value = v.rsp;
        ap.write(o);
      end
      if (v.rsp_valid === 1'b1 && v.rsp_ready !== 1'b1) stall++;
      else if (stall > 0) begin
        hostlink_obs o = hostlink_obs::type_id::create("obs");
        o.kind = OBS_RSP_STALL;
        o.t    = $realtime;
        o.len  = stall;
        ap.write(o);
        stall = 0;
      end
    end
  endtask
endclass

// Cluster monitor: passive, on the cluster clock. Reports every load, row write, row read and
// start the hostlink drives, and every answer the cluster gives (row_rvalid, done). It also
// checks the cluster model's own timing: row_rvalid exactly CLUSTER_RD_LAT clocks after row_re.
class hostlink_cluster_monitor extends uvm_monitor;
  `uvm_component_utils(hostlink_cluster_monitor)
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

  function hostlink_obs make(obs_kind_e kind);
    hostlink_obs o = hostlink_obs::type_id::create("obs");
    o.kind = kind;
    o.t    = $realtime;
    o.sel  = '0;
    o.tile = '0;
    o.addr = '0;
    o.data = '0;
    return o;
  endfunction

  task run_phase(uvm_phase phase);
    bit asked [CLUSTER_RD_LAT] = '{default: 1'b0};  // asked[i]: row_re i + 1 clocks ago
    forever begin
      @(posedge v.cluster_clk);
      if (v.rst_n !== 1'b1) begin
        asked = '{default: 1'b0};
        continue;
      end
      if ((v.row_rvalid === 1'b1) != asked[CLUSTER_RD_LAT - 1])
        `uvm_error("CLUSTER_MODEL", $sformatf("row_rvalid did not come exactly %0d clocks after row_re",
                                              CLUSTER_RD_LAT))
      for (int i = CLUSTER_RD_LAT - 1; i > 0; i--) asked[i] = asked[i - 1];
      asked[0] = v.row_re === 1'b1 && v.busy !== 1'b1;
      if (v.load_we === 1'b1) begin
        hostlink_obs o = make(OBS_LOAD);
        o.sel  = v.load_sel;
        o.tile = v.load_tile;
        o.addr = 12'(v.load_addr);
        o.data = v.load_wdata;
        ap.write(o);
      end
      if (v.row_we === 1'b1) begin
        hostlink_obs o = make(OBS_WRITE);
        o.tile = v.row_tile;
        o.addr = 12'(v.row_addr);
        o.data = 75'(v.row_wdata);
        ap.write(o);
      end
      if (v.row_re === 1'b1) begin
        hostlink_obs o = make(OBS_READ);
        o.tile = v.row_tile;
        o.addr = 12'(v.row_addr);
        ap.write(o);
      end
      if (v.start === 1'b1) ap.write(make(OBS_START));
      if (v.row_rvalid === 1'b1) begin
        hostlink_obs o = make(OBS_RDATA);
        o.value = v.row_rdata;
        ap.write(o);
      end
      if (v.done === 1'b1) begin
        hostlink_obs o = make(OBS_DONE);
        o.error  = v.error;
        o.cycles = v.cycles;
        ap.write(o);
      end
    end
  endtask
endclass

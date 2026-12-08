// The environment: the controller on its sequencer, the hostlink's command and result agents on
// the host side, the hostlink's cluster monitor and the boundary monitor on the boundary, the
// tile-error monitor inside system_cluster, the tile's reference monitor, the scoreboard, the
// coverage and the perf counter.
class system_env extends uvm_env;
  `uvm_component_utils(system_env)
  system_sequencer         sqr;
  system_controller        drv;
  hostlink_cmd_agent       cmd;
  hostlink_rsp_agent       rsp;
  hostlink_cluster_monitor lmon;
  system_boundary_monitor  bmon;
  system_tile_monitor      tmon;
  ref_monitor              rmon;
  system_scoreboard        sb;
  system_coverage          cov;
  system_perf              perf;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    lanes_cfg cfg;
    if (!uvm_config_db #(lanes_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("NOCFG", "lanes_cfg not set")
    // The program must keep every read at least the tiles' MIN_DIST slots after its write.
    if (LATENCY < cfg.min_dist)
      `uvm_fatal("LATENCY", $sformatf("the program was compiled with --latency %0d; the tiles need at least MIN_DIST = %0d",
                                      LATENCY, cfg.min_dist))
    sqr  = system_sequencer::type_id::create("sqr", this);
    drv  = system_controller::type_id::create("drv", this);
    cmd  = hostlink_cmd_agent::type_id::create("cmd", this);
    rsp  = hostlink_rsp_agent::type_id::create("rsp", this);
    lmon = hostlink_cluster_monitor::type_id::create("lmon", this);
    bmon = system_boundary_monitor::type_id::create("bmon", this);
    tmon = system_tile_monitor::type_id::create("tmon", this);
    rmon = ref_monitor::type_id::create("rmon", this);
    sb   = system_scoreboard::type_id::create("sb", this);
    cov  = system_coverage::type_id::create("cov", this);
    perf = system_perf::type_id::create("perf", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    drv.seq_item_port.connect(sqr.seq_item_export);
    drv.cmd_sqr = cmd.sqr;
    rsp.mon.ap.connect(drv.rsp_fifo.analysis_export);
    drv.ap.connect(sb.tile_fifo.analysis_export);
    rmon.ap.connect(sb.ref_fifo.analysis_export);
    drv.link_ap.connect(sb.link_imp);
    drv.link_ap.connect(cov.link_imp);
    cmd.mon.ap.connect(cov.hl_imp);
    rsp.mon.ap.connect(cov.hl_imp);
    lmon.ap.connect(cov.hl_imp);
    bmon.ap.connect(cov.bnd_imp);
    bmon.ap.connect(perf.analysis_export);
    tmon.ap.connect(sb.tile_imp);
    sqr.cfg  = drv.cfg;
    sqr.hcfg = drv.hcfg;
    sqr.ctrl = drv;
    sqr.perf = perf;
  endfunction
endclass

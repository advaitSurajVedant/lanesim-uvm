// Environment: the cluster's driver and monitor, with the tile's reference monitor and scoreboard
class design_env extends uvm_env;
  `uvm_component_utils(design_env)
  lanes_sequencer  sqr;
  design_driver    drv;
  design_monitor   cmon;
  ref_monitor      rmon;
  lanes_scoreboard sb;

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
    sqr  = lanes_sequencer::type_id::create("sqr", this);
    drv  = design_driver::type_id::create("drv", this);
    cmon = design_monitor::type_id::create("cmon", this);
    rmon = ref_monitor::type_id::create("rmon", this);
    sb   = lanes_scoreboard::type_id::create("sb", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    drv.seq_item_port.connect(sqr.seq_item_export);
    cmon.ap.connect(sb.tile_fifo.analysis_export);
    rmon.ap.connect(sb.ref_fifo.analysis_export);
  endfunction
endclass

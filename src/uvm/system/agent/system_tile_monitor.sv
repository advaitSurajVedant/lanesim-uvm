// Tile-error monitor: passive, on the cluster clock. Reports every rise of a tile's error (the
// tile's own output, through system_probe_if), with whether the cluster was busy then, and every
// fall of rst_n. The scoreboard compares the tiles seen with the tiles the controller's model says
// must raise error (src/uvm/README.md, S11).
class system_tile_monitor extends uvm_monitor;
  `uvm_component_utils(system_tile_monitor)
  uvm_analysis_port #(system_tile_obs) ap;
  system_cfg             cfg;
  virtual hostlink_if    v;
  virtual system_probe_if p;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    hostlink_cfg hcfg;
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", hcfg)) `uvm_fatal("NOCFG", "hostlink_cfg not set")
    if (!uvm_config_db #(system_cfg)::get(this, "", "scfg", cfg))   `uvm_fatal("NOCFG", "system_cfg not set")
    v = hcfg.vif;
    p = cfg.pvif;
    if (p == null) `uvm_fatal("NOCFG", "system_cfg.pvif not set")
  endfunction

  task run_phase(uvm_phase phase);
    logic [MAX_TILES-1:0] prev = '0;
    fork
      forever begin
        system_tile_obs o;
        @(negedge v.rst_n);
        o = system_tile_obs::type_id::create("obs");
        o.rst_edge = 1'b1;
        ap.write(o);
      end
      forever begin
        @(posedge v.cluster_clk);
        for (int k = 0; k < MAX_TILES; k++) begin
          if (p.tile_error[k] === 1'b1 && prev[k] !== 1'b1) begin
            system_tile_obs o = system_tile_obs::type_id::create("obs");
            o.tile   = k;
            o.in_run = v.busy === 1'b1;
            ap.write(o);
          end
        end
        prev = p.tile_error;
      end
    join
  endtask
endclass

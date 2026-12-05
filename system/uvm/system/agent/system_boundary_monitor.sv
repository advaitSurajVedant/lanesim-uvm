// Boundary monitor: passive, on the cluster clock. Reports every bit of the boundary between the
// hostlink and the cluster on every clock, as the cluster's ports see it, and every reset with
// what was in progress when it came: busy, and the reads not yet answered.
class system_boundary_monitor extends uvm_monitor;
  `uvm_component_utils(system_boundary_monitor)
  uvm_analysis_port #(system_boundary_obs) ap;
  hostlink_cfg        cfg;
  virtual hostlink_if v;
  longint unsigned    clk_n = 0;
  int unsigned        reads = 0;      // row_re not yet answered by row_rvalid

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "hostlink_cfg not set")
    v = cfg.vif;
  endfunction

  function system_boundary_obs snap();
    system_boundary_obs o = system_boundary_obs::type_id::create("obs");
    o.clk_n      = clk_n;
    o.reads      = reads;
    o.rst_n      = v.rst_n;
    o.load_we    = v.load_we;
    o.load_sel   = v.load_sel;
    o.load_tile  = v.load_tile;
    o.load_addr  = v.load_addr;
    o.load_wdata = v.load_wdata;
    o.row_we     = v.row_we;
    o.row_re     = v.row_re;
    o.row_tile   = v.row_tile;
    o.row_addr   = v.row_addr;
    o.row_wdata  = v.row_wdata;
    o.row_rdata  = v.row_rdata;
    o.row_rvalid = v.row_rvalid;
    o.start      = v.start;
    o.busy       = v.busy;
    o.done       = v.done;
    o.error      = v.error;
    o.cycles     = v.cycles;
    return o;
  endfunction

  task run_phase(uvm_phase phase);
    fork
      forever begin
        system_boundary_obs o;
        @(negedge v.rst_n);
        o = snap();
        o.rst_edge = 1'b1;
        ap.write(o);
        reads = 0;                         // the cluster's read pipeline is reset too
      end
      forever begin
        @(posedge v.cluster_clk);
        clk_n++;
        ap.write(snap());
        if (v.rst_n === 1'b1) begin
          if (v.row_re === 1'b1 && v.busy !== 1'b1) reads++;
          if (v.row_rvalid === 1'b1 && reads > 0)   reads--;
        end
      end
    join
  endtask
endclass

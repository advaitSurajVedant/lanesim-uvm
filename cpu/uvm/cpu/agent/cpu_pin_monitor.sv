// Pin monitor: passive. On every rising edge of clk it reports the external bus and the status
// pins as they are before the edge, and for a transfer that ends at this edge the clocks it
// waited for bus_ready.
class cpu_pin_monitor extends uvm_monitor;
  `uvm_component_utils(cpu_pin_monitor)
  uvm_analysis_port #(cpu_obs) ap;
  cpu_cfg        cfg;
  virtual cpu_if v;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(cpu_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "cpu_cfg not set")
    v = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    longint      cyc     = 0;
    int unsigned waiting = 0;
    forever begin
      cpu_obs o;
      @(posedge v.clk);
      cyc++;
      o = new("pins");
      o.kind      = OBS_PINS;
      o.cyc       = cyc;
      o.rst_n     = v.rst_n === 1'b1;
      o.bus_valid = v.bus_valid === 1'b1;
      o.bus_ready = v.bus_ready === 1'b1;
      o.bus_addr  = v.bus_addr;
      o.bus_wdata = v.bus_wdata;
      o.bus_wstrb = v.bus_wstrb;
      o.bus_rdata = v.bus_rdata;
      o.done      = v.done === 1'b1;
      o.pass      = v.pass === 1'b1;
      o.fail      = v.fail === 1'b1;
      o.fault     = v.fault === 1'b1;
      o.value     = v.value;
      o.waits     = 0;
      if (!o.rst_n || !o.bus_valid) waiting = 0;
      else if (!o.bus_ready) waiting++;
      else begin
        o.waits = waiting;
        waiting = 0;
      end
      ap.write(o);
    end
  endtask
endclass

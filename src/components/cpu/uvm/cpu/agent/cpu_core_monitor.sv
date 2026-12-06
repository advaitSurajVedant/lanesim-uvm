// Core monitor: passive, on probes inside the cpu. On every rising edge of clk it reports the
// request on the core's memory interface (valid, fetch or data, address, data, byte enables),
// the wrapper's answer (ready, read data) and the core's trap, as they are before the edge.
// When rst_n falls it reports what the core was doing, for coverage.
class cpu_core_monitor extends uvm_monitor;
  `uvm_component_utils(cpu_core_monitor)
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

  function cpu_obs sample(obs_kind_e kind);
    cpu_obs o = new("core");
    o.kind  = kind;
    o.rst_n = v.rst_n === 1'b1;
    o.valid = v.core_valid === 1'b1;
    o.instr = v.core_instr === 1'b1;
    o.ready = v.core_ready === 1'b1;
    o.addr  = v.core_addr;
    o.wdata = v.core_wdata;
    o.wstrb = v.core_wstrb;
    o.rdata = v.core_rdata;
    o.trap  = v.core_trap === 1'b1;
    o.pc    = v.core_pc;
    return o;
  endfunction

  task run_phase(uvm_phase phase);
    longint cyc = 0;
    fork
      forever begin
        cpu_obs o;
        @(posedge v.clk);
        cyc++;
        o = sample(OBS_CORE);
        o.cyc = cyc;
        ap.write(o);
      end
      forever begin
        cpu_obs o;
        @(negedge v.rst_n);
        o = sample(OBS_RESET);
        o.cyc = cyc;
        ap.write(o);
      end
    join
  endtask
endclass

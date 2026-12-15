// Bus monitor: passive, on the cpu's external bus (cpu_if, wired by tb_lanesim_top to the bus as
// the cpu sees it: bus_ready after the planted bug of BUGS bit 5, bus_addr before the one of bit
// 6). On every rising edge of host_clk out of reset where bus_valid and bus_ready are high, a
// transfer ends: it reports one lanesim_bus_obs, named by the register its address decodes to.
class lanesim_bus_monitor extends uvm_monitor;
  `uvm_component_utils(lanesim_bus_monitor)
  uvm_analysis_port #(lanesim_bus_obs) ap;
  cpu_cfg        cfg;
  virtual cpu_if v;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(cpu_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("NOCFG", "cpu_cfg not set")
    v = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    forever begin
      @(posedge v.clk);
      if (v.rst_n === 1'b1 && v.bus_valid === 1'b1 && v.bus_ready === 1'b1) begin
        lanesim_bus_obs o = new("bus");
        o.addr  = v.bus_addr;
        o.regn  = regs_e'(v.bus_addr[4:2]);
        o.wstrb = v.bus_wstrb;
        o.store = v.bus_wstrb != 4'b0000;
        o.wdata = v.bus_wdata;
        o.rdata = v.bus_rdata;
        ap.write(o);
      end
    end
  endtask
endclass

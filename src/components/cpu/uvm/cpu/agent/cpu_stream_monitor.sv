// Stream monitor: passive. On every rising edge of clk it reports in_valid, in_ready and in_data
// as they are before the edge, whether a word is taken at this edge (both high, rst_n high), and
// for a take whether it is back to back: in_valid was high in every clock since the take before.
class cpu_stream_monitor extends uvm_monitor;
  `uvm_component_utils(cpu_stream_monitor)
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
    longint cyc     = 0;
    bit     unbroken = 1'b0;           // a take before, and in_valid high in every clock since
    forever begin
      cpu_obs o;
      @(posedge v.clk);
      cyc++;
      o = new("stream");
      o.kind     = OBS_STREAM;
      o.cyc      = cyc;
      o.rst_n    = v.rst_n === 1'b1;
      o.in_valid = v.in_valid === 1'b1;
      o.in_ready = v.in_ready === 1'b1;
      o.in_data  = v.in_data;
      o.take     = o.rst_n && o.in_valid && o.in_ready;
      o.b2b      = o.take && unbroken;
      if (!o.rst_n)          unbroken = 1'b0;
      else if (o.take)       unbroken = 1'b1;
      else if (!o.in_valid)  unbroken = 1'b0;
      ap.write(o);
    end
  endtask
endclass

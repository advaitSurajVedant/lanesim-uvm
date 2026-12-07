// Pin monitor: passive, on host_clk. Counts the host clocks since the release of rst_n and
// reports the first rising edge of done or of fault after each release, with the pins at that
// edge and every tile's error then (lanesim_probe_if). A later change before the next reset is reported as an error: the firmware's report is
// final.
class lanesim_pin_monitor extends uvm_monitor;
  `uvm_component_utils(lanesim_pin_monitor)
  uvm_analysis_port #(lanesim_end) ap;
  lanesim_cfg        cfg;
  virtual lanesim_if v;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(lanesim_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "lanesim_cfg not set")
    v = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    longint     clocks = 0;
    bit         ended  = 1'b0;
    lanesim_end last;
    forever begin
      @(posedge v.host_clk);
      if (v.rst_n !== 1'b1) begin
        clocks = 0;
        ended  = 1'b0;
        continue;
      end
      clocks++;
      if (!ended && (v.done === 1'b1 || v.fault === 1'b1)) begin
        last        = lanesim_end::type_id::create("end");
        last.done   = v.done === 1'b1;
        last.pass   = v.pass === 1'b1;
        last.fail   = v.fail === 1'b1;
        last.fault  = v.fault === 1'b1;
        last.value  = v.value;
        last.tile_error = cfg.pvif.tile_error;
        last.clocks = clocks;
        ended       = 1'b1;
        ap.write(last);
      end else if (ended && ({v.done, v.pass, v.fail, v.fault} !== {last.done, last.pass, last.fail, last.fault}
                             || v.value !== last.value)) begin
        `uvm_error("PINS", $sformatf("the report changed after the end: done %b pass %b fail %b fault %b value %h",
                                     v.done, v.pass, v.fail, v.fault, v.value))
        ended = 1'b0;                     // report the new pins as another end
      end
    end
  endtask
endclass

// Command driver: plays the host's command port. Holds cmd_valid and cmd until cmd_ready, the
// valid/ready rule. With no gap, the next command follows on the next clock.
class hostlink_cmd_driver extends uvm_driver #(hostlink_cmd_item);
  `uvm_component_utils(hostlink_cmd_driver)
  hostlink_cfg        cfg;
  virtual hostlink_if v;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "hostlink_cfg not set")
    v = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    v.cmd_valid <= 1'b0;
    v.cmd       <= '0;
    @(negedge v.host_clk);
    forever begin
      hostlink_cmd_item it;
      seq_item_port.get_next_item(it);
      if (it.gap > 0) begin
        v.cmd_valid <= 1'b0;
        repeat (it.gap) @(negedge v.host_clk);
      end
      v.cmd_valid <= 1'b1;
      v.cmd       <= it.c;
      do @(posedge v.host_clk); while (!(v.rst_n === 1'b1 && v.cmd_ready === 1'b1));
      @(negedge v.host_clk);
      v.cmd_valid <= 1'b0;                 // unless the next command follows at once
      seq_item_port.item_done();
    end
  endtask
endclass

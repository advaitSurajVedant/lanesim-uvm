// Reference driver: one item is one edge of one copy. It sets the copy's 64 lanes of inputs, then
// strobes sample (the monitor takes the outputs and flip-flops before the edge), makes the edge,
// then strobes post (the monitor takes the flip-flops after it). 4 ns per item. The reference has
// no free-running clock: it runs only when a sequence gives it items.
class lanesim_ref_driver extends uvm_driver #(lanesim_ref_item);
  `uvm_component_utils(lanesim_ref_driver)
  lanesim_cfg cfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(lanesim_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("NOCFG", "lanesim_cfg not set")
  endfunction

  task run_phase(uvm_phase phase);
    lanesim_ref_item it;
    forever begin
      seq_item_port.get_next_item(it);
      drive(it);
      seq_item_port.item_done();
    end
  endtask

  task drive(lanesim_ref_item it);
    virtual lanesim_ref_if v;
    if (it.copy >= cfg.ref_vif.size())
      `uvm_fatal("REF_COPIES", $sformatf("reference copy %0d of %0d: build with +define+LANESIM_REF_COPIES=n for more",
                                         it.copy, cfg.ref_vif.size()))
    v = cfg.ref_vif[it.copy];
    for (int l = 0; l < LANES; l++)
      for (int b = 0; b < N_IN; b++) v.in_vec[l][b] = it.in_bits[b][l];
    v.cyc  = it.cyc;
    v.step = it.step;
    #1 v.sample = 1'b1;
    #1 v.sample = 1'b0;
    v.clk = 1'b1;
    #1 v.post = 1'b1;
    #1 v.post = 1'b0;
    v.clk = 1'b0;
  endtask
endclass

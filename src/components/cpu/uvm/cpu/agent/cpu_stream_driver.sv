// Stream driver: plays the source of the input stream (src/components/cpu/README.md, Input
// stream). For each item: in_valid low for the item's gap (clocks), then in_valid and in_data
// held until the word is taken: a rising edge of clk with in_valid, in_ready and rst_n high. Then
// item_done(). With a gap of 0 the next word is offered in the clock after the take: back to
// back. While no word is offered, in_data is junk: the cpu must ignore it. It drives on the
// falling edge of clk and sees the take on the rising edge.
//
// Reset: rst_n low takes nothing, and the word stays offered, as the specification says. To drop
// the words not yet taken at the start of a new stream (in reset), a sequence sets
// cfg.stream_flush. The pattern is the one of hostlink_bus_driver: no process is killed; the
// driver checks the request in every clock of its gap and of its wait, ends its current item
// untaken (item.taken = 0, in_valid low at the next falling edge) and calls item_done(), and
// cpu_stream_seq sends no more items while the request stands. A request with rst_n high is
// ignored: a word is never dropped outside reset.
class cpu_stream_driver extends uvm_driver #(cpu_stream_item);
  `uvm_component_utils(cpu_stream_driver)
  cpu_cfg        cfg;
  virtual cpu_if v;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(cpu_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "cpu_cfg not set")
    v = cfg.vif;
  endfunction

  function bit flush_now();
    return cfg.stream_flush && v.rst_n !== 1'b1;
  endfunction

  task run_phase(uvm_phase phase);
    v.in_valid <= 1'b0;
    v.in_data  <= $urandom;
    @(negedge v.clk);
    forever begin
      cpu_stream_item it;
      seq_item_port.get_next_item(it);
      offer(it);
      seq_item_port.item_done();
    end
  endtask

  // One word. Starts and ends at a falling edge of clk.
  task offer(cpu_stream_item it);
    it.taken = 1'b0;
    if (it.gap > 0) begin
      v.in_valid <= 1'b0;
      repeat (it.gap) begin
        if (flush_now()) return;
        v.in_data <= $urandom;
        @(negedge v.clk);
      end
    end
    if (flush_now()) begin
      v.in_valid <= 1'b0;
      return;
    end
    v.in_valid <= 1'b1;
    v.in_data  <= it.word;
    forever begin
      @(posedge v.clk);
      if (v.rst_n === 1'b1 && v.in_ready === 1'b1) begin
        it.taken = 1'b1;
        break;
      end
      if (flush_now()) break;
    end
    @(negedge v.clk);
    v.in_valid <= 1'b0;                  // unless the next word follows at once
    v.in_data  <= $urandom;
  endtask
endclass

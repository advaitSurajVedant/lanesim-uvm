// Stream driver: plays the source of the input stream (src/components/cpu/README.md, Input
// stream). A sequence gives it words with send(); it offers them in order. Before each word it
// leaves in_valid low for gap_min to gap_max clocks (cfg; 0 clocks with chance 100 - p_gap %),
// then holds in_valid and in_data until the word is taken: a rising edge of clk with in_valid
// and in_ready high and rst_n high. A gap of 0 offers the next word in the clock after the take:
// back to back. While no word is offered, in_data is junk: the cpu must ignore it.
//
// It drives on the falling edge of clk and sees takes on the rising edge. rst_n low takes
// nothing: a word offered then stays offered. flush() drops every word not yet taken.
// taken holds the words taken since the last flush(), in order.
class cpu_stream_driver extends uvm_component;
  `uvm_component_utils(cpu_stream_driver)
  cpu_cfg        cfg;
  virtual cpu_if v;

  logic [31:0]   q[$];                   // words not yet offered
  logic [31:0]   taken[$];               // words taken since the last flush()
  bit            offering = 1'b0;        // a word is on in_data with in_valid high
  logic [31:0]   cur;
  int unsigned   gap = 0;                // clocks of in_valid low left before the next word
  bit            flush_req = 1'b0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(cpu_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "cpu_cfg not set")
    v = cfg.vif;
  endfunction

  function void send(logic [31:0] words[$]);
    foreach (words[k]) q.push_back(words[k]);
  endfunction

  // Drop every word not taken: in_valid falls at the next falling edge.
  function void flush();
    q.delete();
    taken.delete();
    flush_req = 1'b1;
  endfunction

  function int unsigned pick_gap();
    if (cfg.gap_max == 0 || $urandom_range(99) >= cfg.p_gap) return 0;
    return $urandom_range(cfg.gap_max, cfg.gap_min);
  endfunction

  task run_phase(uvm_phase phase);
    v.in_valid <= 1'b0;
    v.in_data  <= $urandom;
    gap = pick_gap();
    forever begin
      @(posedge v.clk);
      if (offering && v.rst_n === 1'b1 && v.in_valid === 1'b1 && v.in_ready === 1'b1) begin
        taken.push_back(cur);
        offering = 1'b0;
        gap      = pick_gap();
      end
      @(negedge v.clk);
      if (flush_req) begin
        offering  = 1'b0;
        flush_req = 1'b0;
        gap       = pick_gap();
      end
      if (!offering) begin
        if (gap > 0) gap--;
        else if (q.size() > 0) begin
          cur      = q.pop_front();
          offering = 1'b1;
        end
      end
      v.in_valid <= offering;
      v.in_data  <= offering ? cur : $urandom;
    end
  endtask
endclass

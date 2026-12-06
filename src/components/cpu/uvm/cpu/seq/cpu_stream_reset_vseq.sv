// cpu_stream_reset_test: rst_n low while a read of IN_DATA waits for a word (gaps of 60 to 120
// clocks), and between words (in a RAM access, after 1 to 30 words taken); rst_n stays low until
// the driver offers a word and 3 clocks more, so the stream is offered in reset. After each reset
// a full run of prog/cpu_stream.c must end in pass with both ends of the stream right.
class cpu_stream_reset_vseq extends cpu_vseq_base;
  `uvm_object_utils(cpu_stream_reset_vseq)
  function new(string name = "cpu_stream_reset_vseq");
    super.new(name);
  endfunction

  // Start a run of 64 words and reset on the falling edge where the core asks for region r:
  // for IN_DATA, a read that has waited 2 clocks or more; for the RAM, after min_takes words.
  task reset_in(map_region_e r, int unsigned min_takes);
    int unsigned n = 0, waited = 0;
    if (vif().rst_n === 1'b1) begin
      reset_on();
      clocks(3);
    end
    stream_start(0, 64);
    reset_off();
    forever begin
      bit in_read;
      @(negedge vif().clk);
      n++;
      in_read = vif().core_valid === 1'b1 && cpu_model::region(vif().core_addr) == MAP_IN_DATA &&
                vif().core_wstrb == 4'b0000;
      waited  = in_read && vif().core_ready !== 1'b1 ? waited + 1 : 0;
      if (r == MAP_IN_DATA && waited >= 2) break;
      if (r == MAP_RAM && p_sequencer.sb.stream_taken.size() >= min_takes && !in_read &&
          vif().core_valid === 1'b1 && cpu_model::region(vif().core_addr) == MAP_RAM) break;
      if (n > p_sequencer.cfg.max_clocks) begin
        `uvm_error("STUCK", $sformatf("no %s request seen in %0d clocks", r.name(), n))
        break;
      end
    end
    reset_now();
    // keep rst_n low until a word is offered, then 3 clocks more: nothing may be taken
    n = 0;
    while (vif().in_valid !== 1'b1 && n < 200) begin
      @(posedge vif().clk);
      n++;
    end
    clocks(3);
  endtask

  task body();
    load("cpu_stream");
    // in a read of IN_DATA that waits
    gaps(60, 120);
    for (int i = 0; i < 3; i++) begin
      reset_in(MAP_IN_DATA, 0);
      gaps(0, 60, 75);
      stream_run(END_PASS, i, 64);
      gaps(60, 120);
    end
    // between words
    gaps(0, 5);
    for (int i = 0; i < 3; i++) begin
      reset_in(MAP_RAM, $urandom_range(30, 1));
      stream_run(END_PASS, i, 64);
    end
    gaps(0, 0);
  endtask
endclass

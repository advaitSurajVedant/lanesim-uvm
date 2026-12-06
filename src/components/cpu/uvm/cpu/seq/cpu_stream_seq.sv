// Sends words to the stream sequencer, in order, each with a gap of gap_min to gap_max clocks
// (0 clocks with chance 100 - p_gap %). Stops early, sending nothing more, while cfg.stream_flush
// is set (see cpu_stream_driver). running counts the instances of this sequence still in body().
class cpu_stream_seq extends uvm_sequence #(cpu_stream_item);
  `uvm_object_utils(cpu_stream_seq)
  logic [31:0] words[$];
  int unsigned gap_min = 0, gap_max = 0, p_gap = 100;
  cpu_cfg      cfg;
  static int unsigned running = 0;

  function new(string name = "cpu_stream_seq");
    super.new(name);
  endfunction

  function int unsigned pick_gap();
    if (gap_max == 0 || $urandom_range(99) >= p_gap) return 0;
    return $urandom_range(gap_max, gap_min);
  endfunction

  task body();
    running++;
    foreach (words[k]) begin
      cpu_stream_item req;
      if (cfg.stream_flush) break;
      req = cpu_stream_item::type_id::create("req");
      req.word = words[k];
      req.gap  = pick_gap();
      start_item(req);
      finish_item(req);
    end
    running--;
  endtask
endclass

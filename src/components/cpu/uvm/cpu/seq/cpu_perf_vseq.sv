// cpu_perf_test: prog/cpu_perf.S with 0 waits on the bus and the stream's words back to back,
// then with 3 waits on the bus and a gap of 8 clocks after each take. The test reads the clocks
// between changes of value from the scoreboard.
class cpu_perf_vseq extends cpu_vseq_base;
  `uvm_object_utils(cpu_perf_vseq)
  int unsigned first[2];          // index of the first change of value of each run
  function new(string name = "cpu_perf_vseq");
    super.new(name);
  endfunction
  task body();
    load("cpu_perf");
    waits(0, 0);
    gaps(0, 0);
    first[0] = p_sequencer.sb.value_seen.size();
    perf_run();
    waits(3, 3);
    gaps(8, 8);
    first[1] = p_sequencer.sb.value_seen.size();
    perf_run();
    waits(0, 0);
    gaps(0, 0);
  endtask

  // A run with 32 words for the stream block.
  task perf_run();
    logic [31:0] words[$];
    if (vif().rst_n === 1'b1) begin
      reset_on();
      clocks(3);
    end
    repeat (32) words.push_back($urandom);
    p_sequencer.strm.flush();
    p_sequencer.strm.send(words);
    mailbox(0, 0, 0);
    run(END_PASS);
  endtask
endclass

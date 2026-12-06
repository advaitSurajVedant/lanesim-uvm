// Base virtual sequence: load a program, preset the mailbox, release reset, wait for the run to
// end and check how it ended; pulse resets; give the stream driver words and check both ends of
// the stream.
//
// A run ends when
//   done has been high for END_CLOCKS clocks           -> it passed or failed, by pass and fail
//   fault and the core's trap have been high END_CLOCKS -> it trapped
//   max_clocks went by, or a request waited STUCK_CLOCKS -> it is stuck (an error)
class cpu_vseq_base extends uvm_sequence;
  `uvm_object_utils(cpu_vseq_base)
  `uvm_declare_p_sequencer(cpu_vsqr)

  localparam int END_CLOCKS   = 100;
  localparam int STUCK_CLOCKS = 2000;

  int unsigned count = 0;         // +COUNT: the program's work per run (0: the sequence's own)
  bit          in_ram = 1'b0;     // the program is in the RAM from RAM_INIT: load() fills the model only
  logic [31:0] stream_words[$];   // the words of the stream run in progress (stream_start())

  function new(string name = "cpu_vseq_base");
    super.new(name);
  endfunction

  function virtual cpu_if vif();
    return p_sequencer.cfg.vif;
  endfunction

  task clocks(int unsigned n);
    repeat (n) @(posedge vif().clk);
  endtask

  // rst_n low 1 ns after the next falling edge.
  task reset_on();
    @(negedge vif().clk);
    reset_now();
  endtask

  // rst_n low 1 ns from now: a sequence that has just seen what it waited for on a falling edge.
  task reset_now();
    #1;
    vif().rst_n = 1'b0;
  endtask

  // rst_n high 1 ns after the next falling edge.
  task reset_off();
    @(negedge vif().clk);
    #1;
    vif().rst_n = 1'b1;
  endtask

  // rst_n low for n clocks, then high.
  task pulse_reset(int unsigned n = 3);
    reset_on();
    clocks(n);
    reset_off();
  endtask

  // Put program <name> into the cpu's RAM and into the model's, in reset. rst_n stays low.
  // With in_ram the cpu's RAM already holds it (tb_cpu_top built with RAM_INIT), so only the
  // model loads it: a RAM that does not hold it shows as a mismatch on the first fetch.
  task load(string name);
    string file = {p_sequencer.cfg.prog_dir, "/", name, ".hex"};
    int    fd   = $fopen(file, "r");
    if (fd == 0) `uvm_fatal("NOPROG", $sformatf("no program %s: run make progs", file))
    $fclose(fd);
    reset_on();
    if (!in_ram) begin
      cpu_ram_load::file = file;
      cpu_ram_load::req  = 1'b1;
      do @(posedge vif().clk); while (cpu_ram_load::req);
    end
    p_sequencer.sb.load(file);
    `uvm_info("PROG", $sformatf("loaded %s", file), UVM_LOW)
  endtask

  task mailbox(logic [31:0] mode, logic [31:0] seed, logic [31:0] n);
    p_sequencer.resp.poke(MBOX_MODE, mode);
    p_sequencer.resp.poke(MBOX_SEED, seed);
    p_sequencer.resp.poke(MBOX_COUNT, n);
  endtask

  // Release reset and wait until the run ends; check that it ended as want says.
  task run(end_e want);
    end_e got;
    reset_off();
    wait_end(got);
    finish_run(want, got);
  endtask

  // Wait until the run ends. got is END_NONE if it is stuck.
  task wait_end(output end_e got);
    int unsigned n = 0, done_n = 0, trap_n = 0, wait_n = 0;
    forever begin
      @(posedge vif().clk);
      n++;
      done_n = vif().done === 1'b1 ? done_n + 1 : 0;
      trap_n = (vif().fault === 1'b1 && vif().core_trap === 1'b1) ? trap_n + 1 : 0;
      wait_n = (vif().core_valid === 1'b1 && vif().core_ready !== 1'b1) ? wait_n + 1 : 0;
      if (done_n >= END_CLOCKS) begin
        got = vif().fail === 1'b1 || vif().pass !== 1'b1 ? END_NONE :
              vif().fault === 1'b1 ? END_PASS_FAULT : END_PASS;
        if (vif().fail === 1'b1)
          `uvm_error("PROGRAM", $sformatf("the program ended in fail, value = %h", vif().value))
        return;
      end
      if (trap_n >= END_CLOCKS) begin
        got = END_TRAP;
        return;
      end
      if (n >= p_sequencer.cfg.max_clocks || wait_n >= STUCK_CLOCKS) begin
        `uvm_error("STUCK", $sformatf("the run did not end after %0d clocks (a request waited %0d clocks)",
                                      n, wait_n))
        got = END_NONE;
        return;
      end
    end
  endtask

  function void finish_run(end_e want, end_e got);
    bit ok = want == got;
    if (!ok) `uvm_error("RUN", $sformatf("the run ended in %s, expected %s", got.name(), want.name()))
    else     `uvm_info("RUN", $sformatf("the run ended in %s", got.name()), UVM_LOW)
    p_sequencer.sb.run_ended(ok);
  endfunction

  // Reset, preset the mailbox, run again the program that is in the RAM.
  task rerun(end_e want, logic [31:0] mode = 0, logic [31:0] seed = 0, logic [31:0] n = 0);
    if (vif().rst_n === 1'b1) begin
      reset_on();
      clocks(3);
    end
    mailbox(mode, seed, n);
    run(want);
  endtask

  // Load, preset the mailbox, run, check the end.
  task run_prog(string name, end_e want, logic [31:0] mode = 0, logic [31:0] seed = 0,
                logic [31:0] n = 0);
    load(name);
    mailbox(mode, seed, n);
    run(want);
  endtask

  // A run of prog/cpu_stream.c (in the RAM): in reset, drop what the stream driver still holds,
  // give it the length n and n random words, mark the program's store area, then run. At the
  // end, check the words taken and the words the program stored (scoreboard check_stream()).
  // mode is the program's MBOX_MODE.
  task stream_run(end_e want, logic [31:0] mode, int unsigned n);
    if (vif().rst_n === 1'b1) begin
      reset_on();
      clocks(3);
    end
    stream_start(mode, n);
    run(want);
    stream_check(mode);
  endtask

  // In reset: the stream's new words, the mailbox, the program's store area marked.
  task stream_start(logic [31:0] mode, int unsigned n);
    stream_words.delete();
    stream_words.push_back(n);
    repeat (n) stream_words.push_back($urandom);
    stream_send(stream_words);
    for (int unsigned i = 0; i <= n; i++)
      p_sequencer.resp.poke(STREAM_ECHO + 4 * i, 32'hdead_0000 | i);
    mailbox(mode, 0, n);
  endtask

  function void stream_check(logic [31:0] mode);
    logic [31:0] echo[$];
    for (int unsigned i = 0; i < stream_words.size(); i++)
      echo.push_back(p_sequencer.resp.peek(STREAM_ECHO + 4 * i));
    p_sequencer.sb.check_stream(stream_words, echo, mode);
  endfunction

  // In reset: drop the words of the stream sequences before (cfg.stream_flush, see
  // cpu_stream_driver), then start a cpu_stream_seq with these words and the gap knobs on the
  // stream sequencer. It runs on beside this sequence; the scoreboard's record of the words taken
  // starts again.
  task stream_send(logic [31:0] words[$]);
    cpu_stream_seq s;
    if (vif().rst_n === 1'b1) `uvm_fatal("STREAM", "stream_send() outside reset")
    p_sequencer.cfg.stream_flush = 1'b1;
    while (cpu_stream_seq::running > 0) @(negedge vif().clk);
    @(negedge vif().clk);
    p_sequencer.cfg.stream_flush = 1'b0;
    p_sequencer.sb.stream_restart();
    s = cpu_stream_seq::type_id::create("stream");
    s.words   = words;
    s.cfg     = p_sequencer.cfg;
    s.gap_min = p_sequencer.cfg.gap_min;
    s.gap_max = p_sequencer.cfg.gap_max;
    s.p_gap   = p_sequencer.cfg.p_gap;
    fork
      s.start(p_sequencer.strm);
    join_none
  endtask

  // Knobs of the stream driver.
  function void gaps(int unsigned min, int unsigned max, int unsigned p = 100);
    p_sequencer.cfg.gap_min = min;
    p_sequencer.cfg.gap_max = max;
    p_sequencer.cfg.p_gap   = p;
  endfunction

  // Knobs of the bus responder.
  function void waits(int unsigned min, int unsigned max, int unsigned p = 100);
    p_sequencer.cfg.wait_min = min;
    p_sequencer.cfg.wait_max = max;
    p_sequencer.cfg.p_wait   = p;
  endfunction

  task body();
  endtask
endclass

// cpu_perf_test: prog/cpu_perf.S with 0 waits on the bus, then with 3 waits. The test reads
// the clocks between changes of value from the scoreboard.
class cpu_perf_vseq extends cpu_vseq_base;
  `uvm_object_utils(cpu_perf_vseq)
  int unsigned first[2];          // index of the first change of value of each run
  function new(string name = "cpu_perf_vseq");
    super.new(name);
  endfunction
  task body();
    load("cpu_perf");
    waits(0, 0);
    first[0] = p_sequencer.sb.value_seen.size();
    rerun(END_PASS);
    waits(3, 3);
    first[1] = p_sequencer.sb.value_seen.size();
    rerun(END_PASS);
    waits(0, 0);
  endtask
endclass

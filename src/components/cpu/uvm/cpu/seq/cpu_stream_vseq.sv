// cpu_stream_test: prog/cpu_stream.c, 64 words per run (+COUNT), five runs: waiting reads with
// the words back to back; waiting reads with gaps of 0 to 20 clocks (one word in four without a
// gap); polling IN_STATUS with gaps of 0 to 20; mixed waiting, polling, byte and half-word loads
// with gaps of 0 to 3; waiting reads with gaps of 6 to 40
class cpu_stream_vseq extends cpu_vseq_base;
  `uvm_object_utils(cpu_stream_vseq)
  function new(string name = "cpu_stream_vseq");
    super.new(name);
  endfunction
  task body();
    int unsigned n = count != 0 ? count : 64;
    load("cpu_stream");
    gaps(0, 0);
    stream_run(END_PASS, 0, n);
    gaps(0, 20, 75);
    stream_run(END_PASS, 0, n);
    gaps(0, 20, 75);
    stream_run(END_PASS, 1, n);
    gaps(0, 3);
    stream_run(END_PASS, 2, n);
    gaps(6, 40);
    stream_run(END_PASS, 0, n);
    gaps(0, 0);
  endtask
endclass

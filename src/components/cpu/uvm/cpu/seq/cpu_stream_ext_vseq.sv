// cpu_stream_ext_test: prog/cpu_stream.c storing each word on the external bus and loading it
// back (MBOX_MODE bit 4), with bus waits of 0 to 20 and stream gaps of 0 to 60 (one in four
// without), by waiting and by polling; then mixed loads with 1 bus wait and the words back to
// back
class cpu_stream_ext_vseq extends cpu_vseq_base;
  `uvm_object_utils(cpu_stream_ext_vseq)
  function new(string name = "cpu_stream_ext_vseq");
    super.new(name);
  endfunction
  task body();
    int unsigned n = count != 0 ? count : 64;
    load("cpu_stream");
    waits(0, 20, 75);
    gaps(0, 60, 75);
    stream_run(END_PASS, 16, n);
    stream_run(END_PASS, 16 | 1, n);
    waits(1, 1);
    gaps(0, 0);
    stream_run(END_PASS, 16 | 2, n);
    waits(0, 0);
  endtask
endclass

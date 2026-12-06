// One word of the input stream, sent by a sequence to the stream driver.
class cpu_stream_item extends uvm_sequence_item;
  `uvm_object_utils(cpu_stream_item)
  logic [31:0] word;
  int unsigned gap = 0;            // clocks with in_valid low before the word is offered
  bit          taken = 1'b0;       // set by the driver: the word was taken (0: ended by a flush)

  function new(string name = "cpu_stream_item");
    super.new(name);
  endfunction

  function void do_copy(uvm_object rhs);
    cpu_stream_item r;
    super.do_copy(rhs);
    $cast(r, rhs);
    word = r.word; gap = r.gap; taken = r.taken;
  endfunction

  function string convert2string();
    return $sformatf("word %h, gap %0d", word, gap);
  endfunction
endclass

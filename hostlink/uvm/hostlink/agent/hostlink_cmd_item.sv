// One command, sent by a sequence to the command driver.
class hostlink_cmd_item extends uvm_sequence_item;
  `uvm_object_utils(hostlink_cmd_item)
  cmd_t        c;
  int unsigned gap = 0;            // host clocks with cmd_valid low before this command

  function new(string name = "hostlink_cmd_item");
    super.new(name);
  endfunction

  function void do_copy(uvm_object rhs);
    hostlink_cmd_item r;
    super.do_copy(rhs);
    $cast(r, rhs);
    c = r.c; gap = r.gap;
  endfunction

  function string convert2string();
    return cmd_str(c);
  endfunction
endclass

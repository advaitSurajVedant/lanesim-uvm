// One host operation, sent by a sequence to a driver.
class host_item extends uvm_sequence_item;
  `uvm_object_utils(host_item)
  host_kind_e    kind;
  string         prog_name = "";
  logic [AW-1:0] ff_base;            // H_PROG: the program's flip-flop base
  instr_t        words[$];           // H_PROG: written from address 0
  row_t          fields[$];          // H_WRITE, H_READ
  row_val_t      values[$];          // H_WRITE
  bit            no_gap  = 1'b0;     // start in the clock right after the previous operation
  bit            no_wait = 1'b0;     // H_READ: return without waiting for the answers

  function new(string name = "host_item");
    super.new(name);
  endfunction

  function void do_copy(uvm_object rhs);
    host_item r;
    super.do_copy(rhs);
    $cast(r, rhs);
    kind = r.kind; prog_name = r.prog_name; ff_base = r.ff_base;
    words = r.words; fields = r.fields; values = r.values;
    no_gap = r.no_gap; no_wait = r.no_wait;
  endfunction

  function string convert2string();
    case (kind)
      H_PROG:  return $sformatf("PROG %s: %0d words, ff_base %0d", prog_name, words.size(), ff_base);
      H_WRITE: return $sformatf("WRITE %0d rows", fields.size());
      H_RUN:   return "RUN";
      H_READ:  return $sformatf("READ %0d rows", fields.size());
      H_RESET: return "RESET";
    endcase
    return "?";
  endfunction
endclass

// UVM checks component names with a regular expression, which needs DPI. Built with
// UVM_NO_DPI (as Verilator needs), it warns about every name instead, so tb_top turns it off.
class skip_name_check extends uvm_visitor #(uvm_component);
  function new(string name = "skip_name_check");
    super.new(name);
  endfunction
  virtual function void visit(uvm_component node);
  endfunction
endclass

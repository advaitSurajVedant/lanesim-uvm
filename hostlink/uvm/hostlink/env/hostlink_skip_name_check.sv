// UVM checks component names with a regular expression, which needs DPI. Built with UVM_NO_DPI
// (as Verilator needs), it warns about every name instead, so the top turns the check off.
class hostlink_skip_name_check extends uvm_visitor #(uvm_component);
  function new(string name = "hostlink_skip_name_check");
    super.new(name);
  endfunction
  virtual function void visit(uvm_component node);
  endfunction
endclass

// The end a sequence expects of a run. Code and detail are the firmware's (src/fw/README.md,
// Reports). same_as and differs_from name an earlier run of the same test by its index.
class lanesim_expect extends uvm_object;
  `uvm_object_utils(lanesim_expect)
  string       what;                     // for the messages
  bit          pass = 1'b1;              // 1: done and pass. 0: done and fail with code
  int unsigned code;
  int          detail       = -1;        // -1: any detail
  int          same_as      = -1;        // pass: value equal to the value of that run
  int          differs_from = -1;        // pass: value not equal to the value of that run

  function new(string name = "lanesim_expect");
    super.new(name);
  endfunction

  function string convert2string();
    string s = pass ? "done, pass" : $sformatf("done, fail, code %0d", code);
    if (!pass && detail >= 0) s = {s, $sformatf(" detail %0d", detail)};
    if (same_as >= 0)         s = {s, $sformatf(", value of run %0d", same_as)};
    if (differs_from >= 0)    s = {s, $sformatf(", value not that of run %0d", differs_from)};
    return s;
  endfunction
endclass

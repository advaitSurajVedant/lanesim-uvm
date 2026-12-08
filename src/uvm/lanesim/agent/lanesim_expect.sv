// What a sequence says about one run, before it starts: the image and plan, whether the run is
// compared with the reference, and the end it expects at the pins. For a compared run the
// scoreboard fills the end from the plan model and the reference (pass and the sum, or code 4 at
// a step). Code and detail are the firmware's (src/fw/README.md, Reports). same_as and
// differs_from name an earlier run of the same test by its index: extra pin checks.
class lanesim_expect extends uvm_object;
  `uvm_object_utils(lanesim_expect)
  string        what;                    // for the messages
  int           index        = -1;       // the run's index in the test, set by the scoreboard
  bit           compared     = 1'b0;     // K0 to K5 against the reference
  bit           cut          = 1'b0;     // a reset ends the run: no end at the pins, not compared
  lanesim_plan  plan;                    // compared: the plan model
  int unsigned  copy;                    // compared: the reference copy
  bit           fault        = 1'b0;     // 1: fault, and no done (a trap)
  bit           pass = 1'b1;             // 1: done and pass. 0: done and fail with code
  int unsigned  code;
  int           detail       = -1;       // -1: any detail
  int           tiles        = -1;       // the tiles in error at the end, bit k = tile k; -1: any
                                         // (a compared run: 0, set by the scoreboard)
  bit           has_value    = 1'b0;     // pass: value must equal value (compared runs: the sum)
  logic [31:0]  value;
  int           same_as      = -1;       // pass: value equal to the value of that run
  int           differs_from = -1;       // pass: value not equal to the value of that run

  function new(string name = "lanesim_expect");
    super.new(name);
  endfunction

  function string convert2string();
    string s = pass ? "done, pass" : $sformatf("done, fail, code %0d", code);
    if (cut)                   return "no end: cut by a reset";
    if (fault)                 return "fault, no done";
    if (!pass && detail >= 0)  s = {s, $sformatf(" detail %0d", detail)};
    if (pass && has_value)     s = {s, $sformatf(", value %h", value)};
    if (same_as >= 0)          s = {s, $sformatf(", value of run %0d", same_as)};
    if (differs_from >= 0)     s = {s, $sformatf(", value not that of run %0d", differs_from)};
    if (tiles >= 0)            s = {s, $sformatf(", tiles in error %b", MAX_TILES'(tiles))};
    return s;
  endfunction
endclass

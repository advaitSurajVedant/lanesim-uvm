// Pin scoreboard: compares each end the pin monitor saw with the end the sequence expects, in
// order. It knows only the pins: done, pass, fail, fault, value. Prints `judged` (ends compared,
// and expected ends that never came) and `mismatches` (those that were not as expected) for
// tools/regress.py.
class lanesim_scoreboard extends uvm_component;
  `uvm_component_utils(lanesim_scoreboard)
  uvm_analysis_imp #(lanesim_end, lanesim_scoreboard) end_imp;

  lanesim_expect exp_q[$];               // expected, not yet seen
  logic [31:0]   values[$];              // the value of each run judged, by run index
  int unsigned   judged     = 0;
  int unsigned   mismatches = 0;
  int unsigned   unexpected = 0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    end_imp = new("end_imp", this);
  endfunction

  // A sequence states the end of the run it is about to start. Returns the run's index.
  function int expect_end(lanesim_expect e);
    exp_q.push_back(e);
    return values.size() + exp_q.size() - 1;
  endfunction

  // A sequence gave up waiting: the oldest expected end never came.
  function void timed_out(longint clocks);
    lanesim_expect e;
    if (exp_q.size() == 0) return;
    e = exp_q.pop_front();
    judged++;
    mismatches++;
    values.push_back('x);
    `uvm_error("LS_END", $sformatf("run %0d (%s): no end after %0d host clocks; expected %s",
                                   values.size() - 1, e.what, clocks, e.convert2string()))
  endfunction

  function void write(lanesim_end got);
    lanesim_expect e;
    string         why = "";
    int            run = values.size();
    if (exp_q.size() == 0) begin
      unexpected++;
      mismatches++;
      `uvm_error("LS_END", $sformatf("an end no run expected: %s", got.convert2string()))
      return;
    end
    e = exp_q.pop_front();
    judged++;
    values.push_back(got.value);
    if (!got.done)                     why = "no done";
    else if (got.fault)                why = "fault";
    else if (got.pass == got.fail)     why = "pass and fail equal";
    else if (e.pass && !got.pass)      why = $sformatf("fail, code %0d detail %0d", got.value[31:28], got.value[27:0]);
    else if (!e.pass && got.pass)      why = "pass";
    else if (!e.pass && got.value[31:28] != e.code)
      why = $sformatf("code %0d", got.value[31:28]);
    else if (!e.pass && e.detail >= 0 && got.value[27:0] != e.detail)
      why = $sformatf("detail %0d", got.value[27:0]);
    else if (e.same_as >= 0 && got.value !== values[e.same_as])
      why = $sformatf("value %h, run %0d had %h", got.value, e.same_as, values[e.same_as]);
    else if (e.differs_from >= 0 && got.value === values[e.differs_from])
      why = $sformatf("value %h, the same as run %0d", got.value, e.differs_from);
    if (why != "") begin
      mismatches++;
      `uvm_error("LS_END", $sformatf("run %0d (%s): %s; expected %s. Pins: %s", run, e.what, why,
                                     e.convert2string(), got.convert2string()))
    end else
      `uvm_info("LS_END", $sformatf("run %0d (%s): as expected (%s). Pins: %s", run, e.what,
                                    e.convert2string(), got.convert2string()), UVM_LOW)
  endfunction

  function void report_phase(uvm_phase phase);
    foreach (exp_q[i]) begin
      judged++;
      mismatches++;
      `uvm_error("LS_END", $sformatf("%s: the test ended before its end came", exp_q[i].what))
    end
    `uvm_info("SB", $sformatf("judged  %0d", judged), UVM_NONE)
    `uvm_info("SB", $sformatf("mismatches  %0d", mismatches), UVM_NONE)
  endfunction
endclass

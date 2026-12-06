// Clocks per instruction, by class (prog/cpu_perf.S). Not a check: it prints the measurements.
// Each block of the program writes its number to value and runs 32 instructions of one class;
// block 1 is empty and gives the cost of the marker, which is subtracted.
class cpu_perf_test extends cpu_base_test;
  `uvm_component_utils(cpu_perf_test)
  cpu_perf_vseq vs;
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function cpu_vseq_base make_vseq();
    vs = cpu_perf_vseq::type_id::create("vs");
    return vs;
  endfunction

  // clocks of block id in the run that starts at change index first, or -1
  function longint block(int unsigned first, int unsigned id);
    for (int unsigned i = first; i + 1 < env.sb.value_seen.size(); i++)
      if (env.sb.value_seen[i] == id && env.sb.value_seen[i + 1] == id + 1)
        return env.sb.value_cyc[i + 1] - env.sb.value_cyc[i];
    return -1;
  endfunction

  function void report_phase(uvm_phase phase);
    string names [23] = '{"", "marker", "ALU, register and immediate (addi)",
      "ALU, two registers (add)", "lui", "compare, two registers (sltu)", "shift by 1 (slli)",
      "shift by 31 (slli)", "branch not taken (bne)", "branch taken (beq)", "jal",
      "auipc + jalr", "auipc", "load word, RAM", "load byte, RAM", "store word, RAM",
      "store byte, RAM", "load word, external bus", "store word, external bus",
      "load, status register", "store, status register", "load word, IN_DATA",
      "load, IN_STATUS"};
    string s = "\n";
    for (int r = 0; r < 2; r++) begin
      longint base = block(vs.first[r], 1);
      s = {s, $sformatf("  run %0d: external bus with %0d waits, stream gap %0d clocks; marker %0d clocks\n",
                        r + 1, r == 0 ? 0 : 3, r == 0 ? 0 : 8, base)};
      for (int unsigned id = 2; id <= 22; id++) begin
        longint c = block(vs.first[r], id);
        if (r == 1 && !(id inside {17, 18, 21})) continue;
        s = {s, $sformatf("    %-40s %6.2f clocks\n", names[id],
                          c < 0 || base < 0 ? -1.0 : real'(c - base) / 32.0)};
      end
    end
    `uvm_info("PERF", s, UVM_NONE)
  endfunction
endclass

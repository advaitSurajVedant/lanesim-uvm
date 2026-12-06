// Coverage (uvm/README.md, Coverage model). The scoreboard samples it from what the monitors saw:
// every finished transfer, every take from the input stream, every read of IN_STATUS, every
// trap, every fall of rst_n.
class cpu_coverage extends uvm_component;
  `uvm_component_utils(cpu_coverage)

  int unsigned n_transfers = 0;

  // Region x read or write x byte enables, every finished transfer.
  covergroup cg_access with function sample(map_region_e r, logic [3:0] wstrb);
    option.per_instance = 1;
    cp_region: coverpoint r;
    cp_kind: coverpoint wstrb {
      bins read    = {4'b0000};
      bins word    = {4'b1111};
      bins half_lo = {4'b0011};
      bins half_hi = {4'b1100};
      bins byte0   = {4'b0001};
      bins byte1   = {4'b0010};
      bins byte2   = {4'b0100};
      bins byte3   = {4'b1000};
    }
    x_region_kind: cross cp_region, cp_kind;
  endgroup

  // Clocks an external transfer waited for bus_ready, reads and writes.
  covergroup cg_wait with function sample(int unsigned waits, bit write);
    option.per_instance = 1;
    cp_waits: coverpoint waits { bins w0 = {0}; bins w1 = {1}; bins w2_5 = {[2:5]}; bins w6_20 = {[6:20]}; }
    cp_dir: coverpoint write { bins read = {0}; bins write = {1}; }
    x_waits_dir: cross cp_waits, cp_dir;
  endgroup

  // Instruction fetch or data access, per region. A fetch from the status registers or the input
  // stream's registers is not a case anyone needs.
  covergroup cg_fetch with function sample(map_region_e r, bit instr);
    option.per_instance = 1;
    cp_region: coverpoint r;
    cp_instr: coverpoint instr { bins data = {0}; bins fetch = {1}; }
    x_region_instr: cross cp_region, cp_instr {
      ignore_bins status_fetch = binsof(cp_region) intersect {MAP_STATUS, MAP_VALUE, MAP_IN_DATA, MAP_IN_STATUS} &&
                                 binsof(cp_instr) intersect {1};
    }
  endgroup

  // Each cause of fault.
  covergroup cg_fault with function sample(cause_e c);
    option.per_instance = 1;
    cp_cause: coverpoint c;
  endgroup

  // What the core was doing when rst_n went low.
  covergroup cg_reset with function sample(rst_when_e w);
    option.per_instance = 1;
    cp_when: coverpoint w { bins idle = {RST_IDLE}; bins ram = {RST_RAM}; bins ext_wait = {RST_EXT_WAIT};
                            bins in_wait = {RST_IN_WAIT}; }
  endgroup

  // Every take from the input stream: the clocks its read of IN_DATA waited, and whether the
  // word came back to back (in_valid high in every clock since the take before).
  covergroup cg_stream with function sample(int unsigned waited, bit b2b);
    option.per_instance = 1;
    cp_wait: coverpoint waited { bins w0 = {0}; bins w1 = {1}; bins many = {[2:$]}; }
    cp_b2b: coverpoint b2b { bins after_gap = {0}; bins back_to_back = {1}; }
  endgroup

  // Every read of IN_STATUS: a word offered or not.
  covergroup cg_poll with function sample(bit full);
    option.per_instance = 1;
    cp_full: coverpoint full { bins empty = {0}; bins full = {1}; }
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_access = new();
    cg_wait   = new();
    cg_fetch  = new();
    cg_fault  = new();
    cg_reset  = new();
    cg_stream = new();
    cg_poll   = new();
  endfunction

  function void sample_transfer(map_region_e r, logic [3:0] wstrb, bit instr, int unsigned waits);
    n_transfers++;
    cg_access.sample(r, wstrb);
    cg_fetch.sample(r, instr);
    if (r == MAP_EXT) cg_wait.sample(waits, wstrb != '0);
    if (r == MAP_NONE) cg_fault.sample(wstrb == '0 ? CAUSE_UNMAPPED_READ : CAUSE_UNMAPPED_WRITE);
  endfunction

  // A read of IN_DATA that ended with a take: the clocks it waited, back to back or not.
  function void sample_take(int unsigned waited, bit b2b);
    cg_stream.sample(waited, b2b);
  endfunction

  // A read of IN_STATUS: what it showed.
  function void sample_poll(bit full);
    cg_poll.sample(full);
  endfunction

  function void sample_trap(cause_e c);
    cg_fault.sample(c);
  endfunction

  function void sample_reset(cpu_obs o);
    map_region_e r = cpu_model::region(o.addr);
    rst_when_e   w = !o.valid ? RST_IDLE : r == MAP_RAM ? RST_RAM :
                     r == MAP_EXT && !o.ready ? RST_EXT_WAIT :
                     r == MAP_IN_DATA && o.wstrb == '0 && !o.ready ? RST_IN_WAIT : RST_OTHER;
    cg_reset.sample(w);
  endfunction

  function real total();
    return (cg_access.get_coverage() + cg_wait.get_coverage() + cg_fetch.get_coverage() +
            cg_fault.get_coverage() + cg_reset.get_coverage() + cg_stream.get_coverage() +
            cg_poll.get_coverage()) / 7.0;
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COVERAGE", $sformatf({"\n",
      "  region x read or write x byte enables (7 x 8)                 %5.1f%%\n",
      "  external waits (0, 1, 2-5, 6-20) x read or write              %5.1f%%\n",
      "  fetch or data x region                                        %5.1f%%\n",
      "  fault cause (unmapped read, write, illegal, misaligned)       %5.1f%%\n",
      "  reset while idle, in a RAM access, a bus wait, an IN_DATA wait %5.1f%%\n",
      "  stream takes: waits 0, 1, many; back to back, after a gap     %5.1f%%\n",
      "  IN_STATUS seen empty, seen full                               %5.1f%%\n",
      "  coverage          %0.1f%%   over %0d transfers"},
      cg_access.get_coverage(), cg_wait.get_coverage(), cg_fetch.get_coverage(),
      cg_fault.get_coverage(), cg_reset.get_coverage(), cg_stream.get_coverage(),
      cg_poll.get_coverage(), total(), n_transfers), UVM_NONE)
  endfunction
endclass

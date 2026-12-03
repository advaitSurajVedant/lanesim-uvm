// Coverage: counts what the stimulus actually exercised (simple counters work in every
// simulator, including Verilator, which does not run covergroups).
class acc_coverage extends uvm_subscriber #(cycle_result);
  `uvm_component_utils(acc_coverage)
  int unsigned resets, resets_while_disabled, adds, holds, overflows, zero_sums;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void write(cycle_result t);
    for (int i = 0; i < LANES; i++) begin
      bit rst, en, carry;
      bit [3:0] sum;
      rst   = t.in_vec[i][IN_rst_LSB];
      en    = t.in_vec[i][IN_en_LSB];
      carry = t.out_vec[i][OUT_carry_LSB];
      sum   = t.out_vec[i][OUT_sum_LSB +: 4];
      if (rst) resets++;
      if (rst && !en) resets_while_disabled++;
      if (!rst && en) adds++;
      if (!rst && !en) holds++;
      if (!rst && en && carry) overflows++;
      if (t.known[i][OUT_sum_LSB +: 4] == 4'hf && sum == 4'd0) zero_sums++;
    end
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COVERAGE", $sformatf({"\n",
      "  resets                 %0d\n",
      "  resets with en = 0     %0d\n",
      "  enabled adds           %0d\n",
      "  holds (en = 0)         %0d\n",
      "  adds that overflowed   %0d\n",
      "  cycles with sum = 0    %0d"},
      resets, resets_while_disabled, adds, holds, overflows, zero_sums), UVM_NONE)
  endfunction
endclass

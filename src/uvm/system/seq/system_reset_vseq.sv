// Resets in traffic: during a RUN (busy high), with READs in flight, and short pulses of half a
// cluster clock with READs in flight. After each, the design is loaded again, both sides get two
// cycles of rst = 1, and the lane stimulus goes on with every row compared.
class system_reset_vseq extends system_vseq_base;
  `uvm_object_utils(system_reset_vseq)
  int unsigned n_each = 3;

  function new(string name = "system_reset_vseq");
    super.new(name);
  endfunction

  task body();
    int unsigned between = n_cycles / (3 * n_each + 1);
    chunk(between);
    repeat (n_each) begin
      reset_and_reload(RST_IN_RUN);
      chunk(between);
    end
    repeat (n_each) begin
      reset_and_reload(RST_IN_READS);
      chunk(between);
    end
    repeat (n_each) begin
      reset_and_reload(RST_IN_READS, p_sequencer.hcfg.vif.cluster_ns / 2.0);
      chunk(between);
    end
  endtask
endclass

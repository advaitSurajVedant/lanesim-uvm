// Coverage: covergroups on what the cluster really did, sampled from the monitor's observations
// as the scoreboard's model reads them (rows_info).
class rows_coverage extends uvm_subscriber #(rows_info);
  `uvm_component_utils(rows_coverage)
  int unsigned runs = 0;

  // C1: every load kind, for every tile
  covergroup cg_load with function sample(load_sel_e sel, int unsigned tile);
    option.per_instance = 1;
    cp_sel:  coverpoint sel { bins prog = {LOAD_PROG}; bins ff_base = {LOAD_FF_BASE};
                              bins xchg = {LOAD_XCHG}; bins len = {LOAD_XCHG_LEN}; }
    cp_tile: coverpoint tile { bins t[] = {[0:TILES-1]}; bins bad = {TILES}; }
    x_sel_tile: cross cp_sel, cp_tile {
      ignore_bins no_tile_xchg = binsof(cp_sel.xchg);
      ignore_bins no_tile_len  = binsof(cp_sel.len);
    }
  endgroup

  // C1: a copy entry's load word with no bit above the used ones set, and with ones above
  covergroup cg_xchg_word with function sample(bit above);
    option.per_instance = 1;
    cp_above: coverpoint above { bins clear = {0}; bins set = {1}; }
  endgroup

  // C2: a write and a read of every tile
  covergroup cg_row with function sample(int unsigned tile, bit is_read);
    option.per_instance = 1;
    cp_tile: coverpoint tile { bins t[] = {[0:TILES-1]}; bins bad = {TILES}; }
    cp_dir:  coverpoint is_read { bins write = {0}; bins read = {1}; }
    x_tile_dir: cross cp_tile, cp_dir;
  endgroup

  // C3: which tile ends last, and all tiles ending together
  covergroup cg_end with function sample(int unsigned last, bit tie);
    option.per_instance = 1;
    cp_last: coverpoint last iff (!tie) { bins t[] = {[0:TILES-1]}; }
    cp_tie:  coverpoint tie { bins one_last = {0}; bins all_equal = {1}; }
  endgroup

  // C4: table lengths, and every source tile x destination tile
  covergroup cg_table with function sample(int unsigned len);
    option.per_instance = 1;
    cp_len: coverpoint len { bins empty = {0}; bins one = {1}; bins some = {[2:63]};
                             bins many = {[64:XCHG_DEPTH-1]}; bins full = {XCHG_DEPTH}; }
  endgroup
  covergroup cg_entry with function sample(int unsigned src, int unsigned dst);
    option.per_instance = 1;
    cp_src: coverpoint src { bins t[] = {[0:TILES-1]}; }
    cp_dst: coverpoint dst { bins t[] = {[0:TILES-1]}; }
    x_src_dst: cross cp_src, cp_dst;
  endgroup

  // C5: stalls seen, and how long a stall lasts (at most XCHG_LAG clocks)
  covergroup cg_stall with function sample(bit seen);
    option.per_instance = 1;
    cp_seen: coverpoint seen { bins none = {0}; bins stalled = {1}; }
  endgroup
  covergroup cg_burst with function sample(int unsigned n);
    option.per_instance = 1;
    cp_n: coverpoint n { bins b[] = {[1:XCHG_LAG]}; }
  endgroup

  // C6: run length in clocks of busy. A full table alone takes XCHG_DEPTH clocks (1,024 at AW = 10).
  covergroup cg_run with function sample(int unsigned clocks);
    option.per_instance = 1;
    cp_clocks: coverpoint clocks { bins short_ = {[1:40]}; bins mid = {[41:200]};
                                   bins long_ = {[201:XCHG_DEPTH-1]}; bins longest = {[XCHG_DEPTH:$]}; }
  endgroup

  // C7: every cause of error
  covergroup cg_error with function sample(error_cause_e cause);
    option.per_instance = 1;
    cp_cause: coverpoint cause;
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_load  = new();
    cg_xchg_word = new();
    cg_row   = new();
    cg_end   = new();
    cg_table = new();
    cg_entry = new();
    cg_stall = new();
    cg_burst = new();
    cg_run   = new();
    cg_error = new();
  endfunction

  function void write(rows_info t);
    foreach (t.causes[e]) if (t.causes[e]) cg_error.sample(error_cause_e'(e));
    case (t.kind)
      O_LOAD: begin
        cg_load.sample(t.sel, t.tile);
        if (t.sel == LOAD_XCHG) cg_xchg_word.sample(t.xchg_above);
      end
      O_ROW_WRITE: cg_row.sample(t.tile, 1'b0);
      O_ROW_READ:  cg_row.sample(t.tile, 1'b1);
      O_RUN:       sample_run(t);
      default: ;
    endcase
  endfunction

  function void sample_run(rows_info t);
    int unsigned longest = 0, n_longest = 0, last = 0;
    bit          tie = 1'b1;
    foreach (t.lens[k]) begin
      if (t.lens[k] != t.lens[0]) tie = 1'b0;
      if (t.lens[k] > longest) begin
        longest   = t.lens[k];
        last      = k;
        n_longest = 1;
      end else if (t.lens[k] == longest) begin
        n_longest++;
      end
    end
    if (tie || n_longest == 1) cg_end.sample(last, tie);
    cg_table.sample(t.x_len);
    foreach (t.srcs[i]) cg_entry.sample(t.srcs[i], t.dsts[i]);
    cg_stall.sample(t.stalls > 0);
    foreach (t.bursts[i]) cg_burst.sample(t.bursts[i]);
    cg_run.sample(t.clocks);
    runs++;
  endfunction

  function real total();
    return (cg_load.get_coverage() + cg_xchg_word.get_coverage() + cg_row.get_coverage() +
            cg_end.get_coverage() + cg_table.get_coverage() + cg_entry.get_coverage() +
            cg_stall.get_coverage() + cg_burst.get_coverage() + cg_run.get_coverage() +
            cg_error.get_coverage()) / 10.0;
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COVERAGE", $sformatf({"\n",
      "  C1 load kind x tile                %5.1f%%\n",
      "  C1 entry word, bits above used     %5.1f%%\n",
      "  C2 row write or read x tile        %5.1f%%\n",
      "  C3 which tile ends last, ties      %5.1f%%\n",
      "  C4 table length                    %5.1f%%\n",
      "  C4 source tile x destination tile  %5.1f%%\n",
      "  C5 stall seen                      %5.1f%%\n",
      "  C5 stall lengths                   %5.1f%%\n",
      "  C6 run length                      %5.1f%%\n",
      "  C7 error causes                    %5.1f%%\n",
      "  coverage          %0.1f%%   over %0d runs"},
      cg_load.get_coverage(), cg_xchg_word.get_coverage(), cg_row.get_coverage(), cg_end.get_coverage(),
      cg_table.get_coverage(), cg_entry.get_coverage(), cg_stall.get_coverage(),
      cg_burst.get_coverage(), cg_run.get_coverage(), cg_error.get_coverage(),
      total(), runs), UVM_NONE)
  endfunction
endclass

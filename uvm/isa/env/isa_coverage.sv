class isa_coverage extends uvm_subscriber #(host_obs);
  `uvm_component_utils(isa_coverage)
  instr_t      prog [PROG_DEPTH];
  int unsigned runs = 0;

  // Read-after-write distance, per source slot. 0 = no write earlier in this run.
  // Priority: the source matches two in-flight writes and must take the younger one.
  covergroup cg_raw with function sample(int unsigned d, int unsigned slot, bit prio);
    option.per_instance = 1;
    cp_dist: coverpoint d {
      bins none    = {0};
      bins d1      = {1};       // v1: bypass from WB              v2: forwarded in EX
      bins d2      = {2};       // v1: from the write before       v2: in OP
      bins d3      = {3};       // v1: from the one before that    v2: in RD2, from WB
      bins d4      = {4};       // v1: the first from the RAM      v2: in RD2, from WB+1
      bins d5      = {5};       //                                 v2: in RD2, from WB+2
      bins far     = {[6:$]};   // v2: the first from the RAM
    }
    cp_slot: coverpoint slot { bins s[] = {[0:3]}; }
    cp_prio: coverpoint prio { bins single = {0}; bins youngest_wins = {1}; }
    x_dist_slot: cross cp_dist, cp_slot;
    x_prio_slot: cross cp_prio, cp_slot { ignore_bins single = binsof(cp_prio.single); }
  endgroup

  covergroup cg_instr with function sample(op_e op, src_kind_e sk, bit dst_ff, tt_kind_e tk);
    option.per_instance = 1;
    cp_op:    coverpoint op { bins nop = {OP_NOP}; bins lut = {OP_LUT}; bins edge_ = {OP_EDGE};
                              bins unknown = default; }
    cp_src:   coverpoint sk;
    cp_dst:   coverpoint dst_ff { bins comb_row = {0}; bins ff_next = {1}; }
    cp_tt:    coverpoint tk;
  endgroup

  covergroup cg_run with function sample(bit bank, int unsigned len, bit ran_off, bit error);
    option.per_instance = 1;
    cp_bank:  coverpoint bank;
    cp_len:   coverpoint len {
      bins len_1     = {1};
      bins len_2_5   = {[2:5]};       // shorter than the pipeline
      bins len_6_40  = {[6:40]};
      bins len_41_up = {[41:PROG_DEPTH-1]};
      bins full      = {PROG_DEPTH};
    }
    cp_end:   coverpoint ran_off { bins edge_ = {0}; bins ran_off_end = {1}; }
    cp_error: coverpoint error;
    x_bank_len: cross cp_bank, cp_len { ignore_bins full = binsof(cp_len.full); }
  endgroup

  logic [AW-1:0] ff_base;
  bit            bank = 1'b0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_raw   = new();
    cg_instr = new();
    cg_run   = new();
    foreach (prog[i]) prog[i] = mk_op(OP_NOP);
  endfunction

  function src_kind_e src_kind(row_t r);
    if (r.addr < 2)        return SK_CONST;
    if (r.addr < ff_base)  return SK_ROW;
    return r.nb ? SK_FF_NEXT : SK_FF_CUR;
  endfunction

  function tt_kind_e tt_kind(logic [15:0] tt);
    if (tt == 16'h0000) return TT_ZERO;
    if (tt == 16'hffff) return TT_ONE;
    if (tt == 16'haaaa) return TT_COPY;
    return TT_OTHER;
  endfunction

  function void write(host_obs t);
    case (t.kind)
      O_PROG_WRITE: prog[t.addr] = t.word;
      O_RUN:        sample_run(t);
      default: ;
    endcase
  endfunction

  function void sample_run(host_obs t);
    instr_t words[$];
    raw4_t  raw[$];
    ff_base = t.ff_base;
    for (int unsigned pc = 0; pc < PROG_DEPTH; pc++) begin
      words.push_back(prog[pc]);
      if (prog[pc].op == OP_EDGE) break;
    end
    raw_distances(words, raw);
    foreach (words[j]) begin
      instr_t w = words[j];
      if (w.op != OP_LUT) cg_instr.sample(w.op, src_kind(w.src0), 1'b0, tt_kind(w.tt));
      else begin
        row_t s [4] = '{w.src0, w.src1, w.src2, w.src3};
        for (int k = 0; k < 4; k++) begin
          cg_instr.sample(w.op, src_kind(s[k]), w.dst.addr >= ff_base, tt_kind(w.tt));
          cg_raw.sample(raw[j][k], k, older_writer_in_flight(words, j, raw[j][k], s[k]));
        end
      end
    end
    cg_run.sample(bank, words.size(), words[words.size() - 1].op != OP_EDGE, t.error);
    if (words[words.size() - 1].op == OP_EDGE) bank = ~bank;
    runs++;
  endfunction

  // The source's latest writer is d slots back and another write to the same row is also
  // within forwarding reach (3 slots on v1, 5 on v2): the tile must pick the younger one.
  function bit older_writer_in_flight(const ref instr_t words[$], int j, int d, row_t s);
    int window = (g_banks == 4) ? 5 : 3;     // how far back forwarding reaches
    if (d == 0 || d >= window) return 1'b0;
    for (int i = j - d - 1; i >= 0 && i >= j - window; i--)
      if (words[i].op == OP_LUT && words[i].dst == s) return 1'b1;
    return 1'b0;
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COVERAGE", $sformatf({"\n",
      "  read-after-write (distance x source slot, bypass priority)  %5.1f%%\n",
      "  instructions (opcode, source kind, destination, table)      %5.1f%%\n",
      "  runs (bank x length, how the run ended, error)              %5.1f%%\n",
      "  coverage          %0.1f%%   over %0d runs"},
      cg_raw.get_coverage(), cg_instr.get_coverage(), cg_run.get_coverage(),
      (cg_raw.get_coverage() + cg_instr.get_coverage() + cg_run.get_coverage()) / 3.0, runs), UVM_NONE)
  endfunction
endclass

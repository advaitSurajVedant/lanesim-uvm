class isa_coverage extends uvm_subscriber #(host_obs);
  `uvm_component_utils(isa_coverage)
  instr_t      prog [PROG_DEPTH];
  int unsigned runs = 0;

  // Distances below MIN_DIST are reads the tile must flag (the error bins). CLOSE_LO..CLOSE_HI
  // is that range, or -1..-1 (no distance) when MIN_DIST = 1.
  localparam int CLOSE_LO = MIN_DIST > 1 ? 1 : -1;
  localparam int CLOSE_HI = MIN_DIST > 1 ? MIN_DIST - 1 : -1;
  // Two writes in flight at legal distances need MIN_DIST < 5; above that the priority bins
  // cannot be hit and do not count.
  localparam int PRIO_WEIGHT = MIN_DIST < FWD_REACH ? 1 : 0;

  // Read-after-write distance, per source slot. 0 = no write earlier in this run. With the
  // tile's MIN_DIST: 1 to MIN_DIST - 1 is a read the tile flags (error), MIN_DIST to 5 is
  // forwarded, 6 and up is read from the state memory.
  // Priority: the source matches two in-flight writes and must take the younger one.
  // err: the error flag after the run.
  covergroup cg_raw with function sample(int d, int unsigned slot, bit prio, bit err);
    option.per_instance = 1;
    cp_dist: coverpoint d {
      bins none    = {0};
      bins d1      = {1};       // forwarded in EX, or flagged
      bins d2      = {2};       // forwarded in OP, or flagged
      bins d3      = {3};       // forwarded in RD2 from WB, or flagged
      bins d4      = {4};       // forwarded in RD2 from the write before WB, or flagged
      bins d5      = {5};       // forwarded in RD2 from the write before that, or flagged
      bins stored  = {[6:$]};   // read from the state memory
    }
    cp_slot: coverpoint slot { bins s[] = {[0:3]}; }
    cp_prio: coverpoint prio { option.weight = PRIO_WEIGHT;
                               bins single = {0}; bins youngest_wins = {1}; }
    cp_err:  coverpoint err;
    x_dist_slot: cross cp_dist, cp_slot;
    // A read below MIN_DIST always sets error, so (close, no error) cannot happen.
    x_dist_err:  cross cp_dist, cp_err {
      ignore_bins close_no_error = binsof(cp_dist) intersect {[CLOSE_LO:CLOSE_HI]} &&
                                   binsof(cp_err) intersect {0};
    }
    x_prio_slot: cross cp_prio, cp_slot { option.weight = PRIO_WEIGHT;
                                          ignore_bins single = binsof(cp_prio.single); }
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

  // The row port at the edges of a run: a write or a read in the clock before start and in
  // the first clock after busy falls, and a read of the row written in the clock before.
  covergroup cg_port with function sample(port_event_e e);
    option.per_instance = 1;
    cp_event: coverpoint e;
  endgroup

  // cfg_ff_base of every run, in the two halves the compare tables of tile_decode use: every
  // value of bits 9:5, every even value of bits 4:0 (the specification keeps it even).
  covergroup cg_ff_base with function sample(logic [AW-1:0] b);
    option.per_instance = 1;
    cp_hi: coverpoint b[AW-1:5] { bins v[] = {[0:(1 << (AW - 5)) - 1]}; }
    cp_lo: coverpoint b[4:1]    { bins v[] = {[0:15]}; }
  endgroup

  logic [AW-1:0] ff_base;
  bit            bank = 1'b0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_raw   = new();
    cg_instr = new();
    cg_run   = new();
    cg_port  = new();
    cg_ff_base = new();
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
      O_PORT_EVENT: cg_port.sample(t.port_ev);
      O_RESET:      bank = 1'b0;
      default: ;
    endcase
  endfunction

  function void sample_run(host_obs t);
    instr_t words[$];
    raw4_t  raw[$];
    ff_base = t.ff_base;
    cg_ff_base.sample(t.ff_base);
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
          cg_raw.sample(raw[j][k], k, older_writer_in_flight(words, j, raw[j][k], s[k]), t.error);
        end
      end
    end
    cg_run.sample(bank, words.size(), words[words.size() - 1].op != OP_EDGE, t.error);
    if (words[words.size() - 1].op == OP_EDGE) bank = ~bank;
    runs++;
  endfunction

  // The source's latest writer is d slots back, at a legal distance, and another write to the
  // same row is also within forwarding reach (5 slots): the tile must pick the younger one.
  function bit older_writer_in_flight(const ref instr_t words[$], int j, int d, row_t s);
    int window = FWD_REACH;                  // how far back forwarding reaches
    if (d < MIN_DIST || d >= window) return 1'b0;
    for (int i = j - d - 1; i >= 0 && i >= j - window; i--)
      if (words[i].op == OP_LUT && words[i].dst == s) return 1'b1;
    return 1'b0;
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COVERAGE", $sformatf({"\n",
      "  read-after-write (distance x source slot, x error, priority)  %5.1f%%\n",
      "  instructions (opcode, source kind, destination, table)      %5.1f%%\n",
      "  runs (bank x length, how the run ended, error)              %5.1f%%\n",
      "  row port (before start, after done, read after write)       %5.1f%%\n",
      "  cfg_ff_base (bits 9:5, even bits 4:0)                       %5.1f%%\n",
      "  coverage          %0.1f%%   over %0d runs"},
      cg_raw.get_coverage(), cg_instr.get_coverage(), cg_run.get_coverage(), cg_port.get_coverage(),
      cg_ff_base.get_coverage(),
      (cg_raw.get_coverage() + cg_instr.get_coverage() + cg_run.get_coverage() +
       cg_port.get_coverage() + cg_ff_base.get_coverage()) / 5.0, runs), UVM_NONE)
  endfunction
endclass

// The instruction-set model: what the tile must do, written as plainly as possible
class isa_model;
  instr_t      prog [PROG_DEPTH];
  row_val_t    rows [ROWS];
  bit          undef [ROWS];          // the row's value is undefined: never written by the host,
                                      // or the result of a LUT that broke a rule or read one
  bit          bank   = 1'b0;
  bit          error  = 1'b0;
  int unsigned cycles = 0;
  int unsigned min_dist;              // a LUT may read a row no sooner than this many slots
                                      // after the LUT that writes it

  function new(int unsigned min_dist = MIN_DIST);
    this.min_dist = min_dist;
    foreach (prog[i]) prog[i] = mk_op(OP_NOP);
    foreach (rows[i]) rows[i] = 'x;
    foreach (undef[i]) undef[i] = 1'b1;
  endfunction

  // The host writes a row.
  function void write_row(int unsigned p, row_val_t v);
    rows[p]  = v;
    undef[p] = 1'b0;
  endfunction

  // Reset: the status goes back to its reset values; the rows and the program stay.
  function void reset();
    bank   = 1'b0;
    error  = 1'b0;
    cycles = 0;
  endfunction

  function int unsigned phys(row_t r, logic [AW-1:0] ff_base);
    return phys_row(r, ff_base, bank);
  endfunction

  // Run from address 0 until EDGE. Returns the instructions executed, EDGE included.
  function int unsigned run(logic [AW-1:0] ff_base);
    int unsigned written [int unsigned];     // physical row -> slot of the latest LUT that wrote it
    for (int unsigned pc = 0; pc < PROG_DEPTH; pc++) begin
      instr_t w = prog[pc];
      case (w.op)
        OP_LUT: begin
          row_val_t a0, a1, a2, a3, y;
          int unsigned s [4];
          bit          close = 1'b0;
          s = '{phys(w.src0, ff_base), phys(w.src1, ff_base), phys(w.src2, ff_base),
                phys(w.src3, ff_base)};
          // the read-after-write rule: no source written fewer than min_dist slots ago
          foreach (s[k])
            if (written.exists(s[k]) && pc - written[s[k]] < min_dist) close = 1'b1;
          written[phys(w.dst, ff_base)] = pc;
          // ...and the bank rule: source k must be a row of bank k
          if (close || w.src0.addr[2:1] != 2'd0 || w.src1.addr[2:1] != 2'd1 ||
              w.src2.addr[2:1] != 2'd2 || w.src3.addr[2:1] != 2'd3) begin
            error = 1'b1;                    // the result is undefined
            rows[phys(w.dst, ff_base)]  = 'x;
            undef[phys(w.dst, ff_base)] = 1'b1;
            continue;
          end
          a0 = rows[s[0]];
          a1 = rows[s[1]];
          a2 = rows[s[2]];
          a3 = rows[s[3]];
          for (int i = 0; i < LANES; i++) y[i] = w.tt[{a3[i], a2[i], a1[i], a0[i]}];
          rows[phys(w.dst, ff_base)]  = y;
          undef[phys(w.dst, ff_base)] = undef[s[0]] | undef[s[1]] | undef[s[2]] | undef[s[3]];
        end
        OP_EDGE: begin
          bank = ~bank;
          cycles++;
          return pc + 1;
        end
        OP_NOP: ;
        default: error = 1'b1;               // unknown opcode: flagged, runs as a NOP
      endcase
    end
    error = 1'b1;                            // no EDGE before the end of program memory
    return PROG_DEPTH;
  endfunction
endclass

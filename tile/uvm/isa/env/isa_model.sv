// The instruction-set model: what any LaneSim tile must do, written as plainly as possible
class isa_model;
  instr_t      prog [PROG_DEPTH];
  row_val_t    rows [ROWS];
  bit          bank   = 1'b0;
  bit          error  = 1'b0;
  int unsigned cycles = 0;
  int unsigned banks  = 1;           // 4: v2's bank rule (source k in bank k), else error

  function new();
    foreach (prog[i]) prog[i] = mk_op(OP_NOP);
    foreach (rows[i]) rows[i] = 'x;
  endfunction

  function int unsigned phys(row_t r, logic [AW-1:0] ff_base);
    return phys_row(r, ff_base, bank);
  endfunction

  // Run from address 0 until EDGE. Returns the instructions executed, EDGE included.
  function int unsigned run(logic [AW-1:0] ff_base);
    for (int unsigned pc = 0; pc < PROG_DEPTH; pc++) begin
      instr_t w = prog[pc];
      case (w.op)
        OP_LUT: begin
          row_val_t a0, a1, a2, a3, y;
          if (banks == 4 && (w.src0.addr[2:1] != 2'd0 || w.src1.addr[2:1] != 2'd1 ||
                             w.src2.addr[2:1] != 2'd2 || w.src3.addr[2:1] != 2'd3)) begin
            error = 1'b1;                    // the result is undefined: the row becomes x
            rows[phys(w.dst, ff_base)] = 'x;
            continue;
          end
          a0 = rows[phys(w.src0, ff_base)];
          a1 = rows[phys(w.src1, ff_base)];
          a2 = rows[phys(w.src2, ff_base)];
          a3 = rows[phys(w.src3, ff_base)];
          for (int i = 0; i < LANES; i++) y[i] = w.tt[{a3[i], a2[i], a1[i], a0[i]}];
          rows[phys(w.dst, ff_base)] = y;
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

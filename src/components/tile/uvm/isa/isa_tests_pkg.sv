// isa_tests_pkg: the instruction-level UVM tests for the tile. uvm/README.md is the test plan.
//
// Every program keeps the tile's bank rule (source k of a LUT reads a row in bank k,
// addr[2:1] == k), except the one in isa_error_test that breaks it on purpose. Every program
// keeps every read at least MIN_DIST slots after its write, except those of isa_dist_test and
// the distances below MIN_DIST in isa_bypass_test, which break it on purpose.
//
//   test               what it runs                                        what it is for
//   -----------------  --------------------------------------------------  ------------------------------
//   isa_smoke_test     one short hand-written program, 3 runs              the environment works
//   isa_bypass_test    every read-after-write distance 1..7 on every        the check below MIN_DIST, each
//                      source slot, NOP and LUT gaps, priority, chains,     forwarding path by itself, and
//                      flip-flop banks, EDGE right behind a write           the corner cases around them
//   isa_short_test     programs shorter than the pipeline: EDGE only,       fetch stop, squash, drain
//                      NOP + EDGE, 2..6 instructions
//   isa_random_test    random programs, mixed knobs                        everything, a little
//   isa_hazard_test    random, most sources read a result MIN_DIST..7      forwarding under load
//                      slots old
//   isa_dist_test      random, with reads closer than MIN_DIST planted     error for a read too soon
//   isa_ff_test        random, many flip-flop writes, 12 runs each         bank flips across runs
//   isa_host_test      every row written and read back, both banks          the host port and bank rule
//   isa_port_test      row writes and reads in the clock before start,       the row port's registers at
//                      in the first clock after done, read after write       the edges of a run
//   isa_error_test     a LUT that breaks the bank rule on each source;     error flag, stopping at the end
//                      opcodes 7 to 15; a program with no EDGE, then one
//   isa_ffbase_test    random programs, ff_base's high half through every   the compare tables, every
//                      value, its low half through every even value        cfg_ff_base bit but bit 0
//   isa_count_test     one program, 65,540 runs                            the cycle counter past 2^16
//   isa_top_test       every row by the host, ff_base in the upper half;    the top address bits and the
//                      a program longer than half the program memory       compare by halves, at any AW
//   isa_closure_test   all of the above in one simulation                  coverage in one place: must
//                                                                          reach 100% of every covergroup
//
//   +PROGS=n  programs for the random tests      +RUNS=n  runs per program
package isa_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import tile_pkg::*;
  import isa_gen_pkg::*;
  import isa_uvm_pkg::*;

  `include "uvm/isa/tests/isa_base_test.sv"

  // A program with a small fixed row map:
  //   rows 0-7     constants: row 2b is 0, row 2b+1 is 1, in bank b
  //   rows 8-15    8 inputs, 2 per bank: in_row(b, i) is input i of bank b
  //   rows 16-47   comb rows, 8 per bank: comb(b, i)
  //   48-55        4 flip-flop pairs, one per bank: ff48 in bank 0, ff50 in 1, ff52 in 2, ff54 in 3
  // A row's bank is addr[2:1]. Directed sequences write their own words, then call make_map().
  function automatic isa_prog small_prog(string name);
    isa_prog p = new();
    p.name    = name;
    p.ff_base = 48;
    p.n_ff    = 4;
    p.n_in    = 8;
    p.words.delete();
    return p;
  endfunction

  function automatic row_t zero(int b);  return fld(2 * b);      endfunction
  function automatic row_t one(int b);   return fld(2 * b + 1);  endfunction
  function automatic row_t in_row(int b, int i = 0);  return fld(8 + 2 * b + i);  endfunction
  function automatic row_t comb(int b, int i);  return fld(16 + 8 * (i / 2) + 2 * b + i % 2);  endfunction
  function automatic row_t ff(int b, bit nb = 1'b0);  return fld(48 + 2 * b, nb);  endfunction
  // the inputs of every bank, one per source slot, with one slot replaced
  function automatic void ins(output row_t s [4], input int i = 0);
    for (int b = 0; b < 4; b++) s[b] = in_row(b, i);
  endfunction

  // Truth table: y = src[a] ^ src[b] (a copy of src[a] when a == b).
  function automatic logic [15:0] tt_xor(int a, int b);
    logic [15:0] tt;
    for (int idx = 0; idx < 16; idx++) tt[idx] = (a == b) ? idx[a] : (idx[a] ^ idx[b]);
    return tt;
  endfunction

  `include "uvm/isa/seq/isa_smoke_vseq.sv"
  `include "uvm/isa/tests/isa_smoke_test.sv"
  `include "uvm/isa/seq/isa_bypass_vseq.sv"
  `include "uvm/isa/tests/isa_bypass_test.sv"
  `include "uvm/isa/seq/isa_short_vseq.sv"
  `include "uvm/isa/tests/isa_short_test.sv"
  `include "uvm/isa/tests/isa_random_test.sv"
  `include "uvm/isa/tests/isa_hazard_test.sv"
  `include "uvm/isa/tests/isa_ff_test.sv"
  `include "uvm/isa/tests/isa_ffbase_test.sv"
  `include "uvm/isa/seq/isa_count_vseq.sv"
  `include "uvm/isa/tests/isa_count_test.sv"
  `include "uvm/isa/seq/isa_host_vseq.sv"
  `include "uvm/isa/tests/isa_host_test.sv"
  `include "uvm/isa/seq/isa_port_vseq.sv"
  `include "uvm/isa/tests/isa_port_test.sv"
  `include "uvm/isa/seq/isa_dist_vseq.sv"
  `include "uvm/isa/tests/isa_dist_test.sv"
  `include "uvm/isa/seq/isa_error_vseq.sv"
  `include "uvm/isa/tests/isa_error_test.sv"
  `include "uvm/isa/seq/isa_top_vseq.sv"
  `include "uvm/isa/tests/isa_top_test.sv"
  `include "uvm/isa/seq/isa_closure_vseq.sv"
  `include "uvm/isa/tests/isa_closure_test.sv"

endpackage

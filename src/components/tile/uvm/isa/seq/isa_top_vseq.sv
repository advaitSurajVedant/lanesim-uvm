// isa_top_test: the top address bits, at every AW (tile_pkg). From the package constants:
//   1. every row written and read back by the host, with the first flip-flop row TOP_FF_BASE in
//      the upper half of the rows and in the middle of both compare halves, so rows lie below,
//      at and above it in the high half, each with a low half below and at or above its own
//      (isa_host_vseq; the rows above it are flip-flop pairs, on both banks);
//   2. a random program longer than half the program memory (PROG_DEPTH / 2 + 1 words), its 8
//      flip-flop pairs in the top 16 rows, run n_runs times: LUTs read and write rows of the
//      upper half and the last row, on both banks.
class isa_top_vseq extends isa_vseq_base;
  `uvm_object_utils(isa_top_vseq)
  int unsigned n_runs = 3;

  // The first flip-flop row of part 1: in the upper half; its high half 2^(CMP_HI_W - 1) + 1, its
  // low half 2^(CMP_LO_W - 1). 560 at AW = 10.
  localparam int TOP_FF_BASE = ROWS / 2 + (1 << CMP_LO_W) + (1 << (CMP_LO_W - 1));

  function new(string name = "isa_top_vseq");
    super.new(name);
  endfunction

  task body();
    isa_host_vseq host = isa_host_vseq::type_id::create("host_mid");
    isa_prog      p    = new();
    host.n_ff = (ROWS - TOP_FF_BASE) / 2;
    host.start(m_sequencer, this);
    p.name   = "long";
    p.ff_set = ROWS - 16;
    if (!p.randomize() with { n_ff == 8; p_ff_dst >= 20; })
      `uvm_fatal("RAND", "could not randomize the program knobs")
    p.n_slots = PROG_DEPTH / 2;           // and EDGE: PROG_DEPTH / 2 + 1 words
    p.build();
    run_prog(p, n_runs);
  endtask
endclass

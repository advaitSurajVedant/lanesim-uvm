// lanesim_tile_v2: the LaneSim tile as a 6-stage pipeline around block RAM.
//
// Same instruction set as v0 (LUT, EDGE, NOP), same program format, same bank rule, so the same
// compiled program runs on both and v0 is the reference v2 is checked against. What changed is
// the inside: every memory is a synchronous block RAM, so the work of one instruction is spread
// over six clocks and a new instruction starts every clock.
//
//   stage  register(s) it holds          what happens in it
//   -----  ----------------------------  --------------------------------------------------------
//   PC     pc                            program RAM reads prog[pc]
//   IF     (program RAM output)          bank rule: logical row fields -> physical rows;
//                                        EDGE seen here stops fetch and squashes the next slot
//   DEC    dec_*                         physical source rows go to the 4 state RAM copies
//   RD     rd_*   (state RAM latch)      the 4 rows are read
//   EX     ex_*   (state RAM out reg)    bypass, then 64 16-to-1 muxes (the lane bank) -> y
//   WB     wb_*                          y is written into all 4 state RAM copies
//
// Hazards. A LUT writes its row at the end of WB, 5 clocks after it was issued; a LUT issued d
// slots later reads its rows at the end of DEC, d + 2 clocks after the writer was issued. So a
// reader sees the write in the RAM only if d >= 4. For d = 1, 2, 3 the bypass forwards the result
// from wb_*, wb1_* or wb2_* (the WB register and the two writes before it). BYPASS has one bit
// per path (bit 0: 1 slot old, bit 1: 2, bit 2: 3); with a path off, the compiler must keep reads
// that far from their writes (lsc --latency), and the testbench uses that to check each path
// separately (make mutant-lockstep).
//
// EDGE. EDGE flows down the pipeline like any instruction. When it reaches WB every LUT before it
// has been written, so the bank flips, done pulses and the tile goes idle: N instructions take
// N + 6 clocks from start to done.
//
// Truth-table fan-out. The 16-bit table drives one 16-to-1 mux in each of the 64 lanes. Instead of
// one register with a fan-out of 64, EX holds TT_COPIES copies, each feeding LANES / TT_COPIES
// lanes, and they are marked keep so synthesis does not merge them back.
//
// Host port: as v0, except that row reads are synchronous like the RAM: raise row_re with
// row_addr, and row_rdata is valid 2 clocks later, flagged by row_rvalid. Reads and writes only
// while idle.
module lanesim_tile_v2
  import lanesim_pkg::*;
#(
  parameter int LANES      = DEFAULT_LANES,
  parameter int PROG_DEPTH = 1024,
  parameter logic [2:0] BYPASS = 3'b111,
  parameter int TT_COPIES  = 4
) (
  input  logic                          clk,
  input  logic                          rst_n,

  input  logic [AW-1:0]                 cfg_ff_base,   // first flip-flop row (even)

  // Host: program load (only while idle)
  input  logic                          prog_we,
  input  logic [$clog2(PROG_DEPTH)-1:0] prog_addr,
  input  instr_t                        prog_wdata,

  // Host: row access by logical row field {nb, addr} (only while idle)
  input  logic                          row_we,
  input  logic                          row_re,
  input  row_t                          row_addr,
  input  logic [LANES-1:0]              row_wdata,
  output logic [LANES-1:0]              row_rdata,
  output logic                          row_rvalid,    // row_rdata holds the row asked 2 clocks ago

  // Host: run one simulated cycle
  input  logic                          start,
  output logic                          busy,
  output logic                          done,
  output logic                          error,
  output logic [31:0]                   cycles
);

  localparam int PAW   = $clog2(PROG_DEPTH);
  localparam int GROUP = LANES / TT_COPIES;      // lanes fed by one copy of the truth table

  typedef logic [AW-1:0] phys_t;

  logic bank;                                    // which row of each flip-flop pair is current

  // ============================================================================================
  // PC: fetch one instruction per clock until EDGE (or the end of program memory)
  // ============================================================================================
  logic           fetching;
  logic [PAW-1:0] pc;
  logic           if_valid, if_last;
  instr_t         if_ir;                         // program RAM output: the IF stage
  logic           kill;                          // IF holds EDGE or the last slot: stop fetching

  lanesim_sdp_ram #(.WIDTH(IW), .DEPTH(PROG_DEPTH), .OUT_REG(1'b0)) u_prog (
    .clk  (clk),
    .we   (prog_we && !busy),
    .waddr(prog_addr),
    .wdata(prog_wdata),
    .re   (fetching),
    .raddr(pc),
    .rdata(if_ir)
  );

  // ============================================================================================
  // IF: decode, apply the bank rule, decide whether this is the end of the run
  // ============================================================================================
  logic  if_known, if_lut, if_edge;
  phys_t if_src [4];
  phys_t if_dst;

  assign if_lut   = (if_ir.op == OP_LUT);
  assign if_edge  = (if_ir.op == OP_EDGE);
  assign if_known = if_lut || if_edge || (if_ir.op == OP_NOP);
  assign kill     = if_valid && (if_edge || if_last);

  assign if_src[0] = phys_row(if_ir.src0, cfg_ff_base, bank);
  assign if_src[1] = phys_row(if_ir.src1, cfg_ff_base, bank);
  assign if_src[2] = phys_row(if_ir.src2, cfg_ff_base, bank);
  assign if_src[3] = phys_row(if_ir.src3, cfg_ff_base, bank);
  assign if_dst    = phys_row(if_ir.dst,  cfg_ff_base, bank);

  // ============================================================================================
  // Pipeline registers. Each stage carries: valid, wr (it is a LUT that writes), its rows,
  // and end-of-run flags (edge: a normal EDGE; stop: ran off the end of program memory).
  // ============================================================================================
  logic        dec_valid, dec_wr, dec_edge, dec_stop;
  logic [15:0] dec_tt;
  phys_t       dec_src [4];
  phys_t       dec_dst;

  logic        rd_valid, rd_wr, rd_edge, rd_stop;
  logic [15:0] rd_tt;
  phys_t       rd_src [4];
  phys_t       rd_dst;

  logic        ex_valid, ex_wr, ex_edge, ex_stop;
  logic [15:0] ex_tt [TT_COPIES];                // TT_COPIES registers, see g_tt below
  phys_t       ex_src [4];
  phys_t       ex_dst;

  logic             wb_valid, wb_wr, wb_edge, wb_stop;
  phys_t            wb_dst;
  logic [LANES-1:0] wb_y;

  // The two writes before the one in WB, kept for the bypass (results 2 and 3 slots old).
  logic             wb1_wr, wb2_wr;
  phys_t            wb1_dst, wb2_dst;
  logic [LANES-1:0] wb1_y, wb2_y;

  // ============================================================================================
  // State memory: 4 copies, one per source operand. Every write goes to all 4, so they always
  // hold the same rows; each copy's single read port serves one source. Copy 0's read port also
  // serves the host while the tile is idle.
  // ============================================================================================
  logic             st_we;
  phys_t            st_waddr;
  logic [LANES-1:0] st_wdata;
  phys_t            st_raddr [4];
  logic [LANES-1:0] st_rdata [4];               // valid in EX (RAM output register)
  phys_t            host_row;

  assign host_row = phys_row(row_addr, cfg_ff_base, bank);

  always_comb begin
    if (busy) begin
      st_we    = wb_valid && wb_wr;
      st_waddr = wb_dst;
      st_wdata = wb_y;
    end else begin
      st_we    = row_we;
      st_waddr = host_row;
      st_wdata = row_wdata;
    end
    for (int k = 0; k < 4; k++) st_raddr[k] = dec_src[k];
    if (!busy) st_raddr[0] = host_row;
  end

  for (genvar k = 0; k < 4; k++) begin : g_state
    lanesim_sdp_ram #(.WIDTH(LANES), .DEPTH(ROWS), .OUT_REG(1'b1)) u_copy (
      .clk  (clk),
      .we   (st_we),
      .waddr(st_waddr),
      .wdata(st_wdata),
      .re   (1'b1),
      .raddr(st_raddr[k]),
      .rdata(st_rdata[k])
    );
  end

  assign row_rdata = st_rdata[0];

  // ============================================================================================
  // EX: bypass, then the lane bank
  // ============================================================================================
  logic [LANES-1:0] opnd [4];                    // the source rows after the bypass
  logic [LANES-1:0] y;

  always_comb begin
    for (int k = 0; k < 4; k++) begin
      opnd[k] = st_rdata[k];
      // youngest write wins
      if      (BYPASS[0] && wb_valid && wb_wr && wb_dst  == ex_src[k]) opnd[k] = wb_y;   // 1 slot old
      else if (BYPASS[1] && wb1_wr            && wb1_dst == ex_src[k]) opnd[k] = wb1_y;  // 2 slots old
      else if (BYPASS[2] && wb2_wr            && wb2_dst == ex_src[k]) opnd[k] = wb2_y;  // 3 slots old
    end
    for (int i = 0; i < LANES; i++) begin
      y[i] = ex_tt[i / GROUP][{opnd[3][i], opnd[2][i], opnd[1][i], opnd[0][i]}];
    end
  end

  // ============================================================================================
  // Datapath registers (no reset: they only matter when the matching valid bit is set)
  // ============================================================================================
  always_ff @(posedge clk) begin
    // IF -> DEC
    dec_tt  <= if_ir.tt;
    dec_src <= if_src;
    dec_dst <= if_dst;
    // DEC -> RD
    rd_tt   <= dec_tt;
    rd_src  <= dec_src;
    rd_dst  <= dec_dst;
    // RD -> EX (the truth table goes through g_tt)
    ex_src  <= rd_src;
    ex_dst  <= rd_dst;
    // EX -> WB
    wb_dst  <= ex_dst;
    wb_y    <= y;
    // WB -> bypass history
    wb1_dst <= wb_dst;
    wb1_y   <= wb_y;
    wb2_dst <= wb1_dst;
    wb2_y   <= wb1_y;
  end

  // The truth table into EX, as TT_COPIES separate registers. Each is its own variable marked
  // keep / dont_touch so synthesis cannot merge them back into one (they always hold the same
  // value, which is exactly what a merge looks for).
  for (genvar c = 0; c < TT_COPIES; c++) begin : g_tt
    (* keep = "true", dont_touch = "true", equivalent_register_removal = "no" *) logic [15:0] q;
    always_ff @(posedge clk) q <= rd_tt;
    assign ex_tt[c] = q;
  end

  // ============================================================================================
  // Control: valid bits, fetch, end of run
  // ============================================================================================
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy      <= 1'b0;
      done      <= 1'b0;
      error     <= 1'b0;
      bank      <= 1'b0;
      cycles    <= '0;
      fetching  <= 1'b0;
      pc        <= '0;
      if_valid  <= 1'b0;
      if_last   <= 1'b0;
      {dec_valid, dec_wr, dec_edge, dec_stop} <= '0;
      {rd_valid,  rd_wr,  rd_edge,  rd_stop}  <= '0;
      {ex_valid,  ex_wr,  ex_edge,  ex_stop}  <= '0;
      {wb_valid,  wb_wr,  wb_edge,  wb_stop}  <= '0;
      wb1_wr    <= 1'b0;
      wb2_wr    <= 1'b0;
    end else begin
      done <= 1'b0;

      // PC -> IF
      if (!busy && start) begin
        busy     <= 1'b1;
        fetching <= 1'b1;
        pc       <= '0;
        if_valid <= 1'b0;
      end else begin
        if_valid <= fetching && !kill;
        if_last  <= (pc == PAW'(PROG_DEPTH - 1));
        if (fetching) begin
          if (pc == PAW'(PROG_DEPTH - 1)) fetching <= 1'b0;
          else                            pc       <= pc + 1'b1;
        end
        if (kill) fetching <= 1'b0;
      end

      // IF -> DEC
      dec_valid <= if_valid;
      dec_wr    <= if_valid && if_lut;
      dec_edge  <= if_valid && if_edge;
      dec_stop  <= if_valid && if_last && !if_edge;
      if (if_valid && !if_known) error <= 1'b1;   // unknown opcode: run it as a NOP, flag it

      // DEC -> RD -> EX -> WB
      {rd_valid, rd_wr, rd_edge, rd_stop} <= {dec_valid, dec_wr, dec_edge, dec_stop};
      {ex_valid, ex_wr, ex_edge, ex_stop} <= {rd_valid,  rd_wr,  rd_edge,  rd_stop};
      {wb_valid, wb_wr, wb_edge, wb_stop} <= {ex_valid,  ex_wr,  ex_edge,  ex_stop};
      wb1_wr <= wb_valid && wb_wr;
      wb2_wr <= wb1_wr;

      // WB: the end of the run
      if (wb_valid && wb_edge) begin
        bank   <= ~bank;                  // every flip-flop's next value becomes its current value
        busy   <= 1'b0;
        done   <= 1'b1;
        cycles <= cycles + 1;
      end else if (wb_valid && wb_stop) begin
        error  <= 1'b1;                   // no EDGE before the end of program memory
        busy   <= 1'b0;
        done   <= 1'b1;
      end
    end
  end

  // Host reads: the answer comes out of copy 0's output register 2 clocks later
  logic [1:0] re_pipe;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) re_pipe <= '0;
    else        re_pipe <= {re_pipe[0], row_re && !busy};
  end
  assign row_rvalid = re_pipe[1];

endmodule

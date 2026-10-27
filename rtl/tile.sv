// lanesim_tile_v0: the simplest correct LaneSim tile.
//
// A tile runs a compiled design as a program of LUT instructions, for LANES tests at once.
// Every row of state memory is LANES bits wide and bit i of every row belongs to test i, so one
// instruction evaluates one LUT of the design for every test in the same clock.
//
// Version 0 is built for clarity, not speed:
//   - one instruction per clock, no pipeline, so there are no hazards to think about;
//   - memories with asynchronous reads (fine in simulation; on an FPGA they would become LUT RAM,
//     not block RAM). Version 1 will pipeline the same instruction set around block RAM.
//
// How the host uses it, once per simulated clock cycle of the design:
//   1. while idle: write the input rows (row_we), then pulse start
//   2. the tile runs the program until EDGE: about one clock per LUT in the design
//   3. done pulses; the host reads the output rows (row_rdata is combinational)
// Before the first cycle the host loads the program (prog_we) and writes the rows listed in the
// compiler's map: constant rows 0 and 1, and both banks of every flip-flop row.
module lanesim_tile_v0
  import lanesim_pkg::*;
#(
  parameter int LANES      = DEFAULT_LANES,
  parameter int PROG_DEPTH = 1024
) (
  input  logic                          clk,
  input  logic                          rst_n,

  // Configuration from the compiler's map; hold it steady
  input  logic [AW-1:0]                 cfg_ff_base,   // first flip-flop row (even)

  // Host: program load (only while idle)
  input  logic                          prog_we,
  input  logic [$clog2(PROG_DEPTH)-1:0] prog_addr,
  input  instr_t                        prog_wdata,

  // Host: row access by logical row field {nb, addr} (writes only while idle)
  input  logic                          row_we,
  input  row_t                          row_addr,
  input  logic [LANES-1:0]              row_wdata,
  output logic [LANES-1:0]              row_rdata,

  // Host: run one simulated cycle
  input  logic                          start,         // one-clock pulse while idle
  output logic                          busy,          // running the program
  output logic                          done,          // one-clock pulse after EDGE
  output logic                          error,         // sticky: bad opcode or ran off the end
  output logic [31:0]                   cycles         // simulated cycles completed
);

  localparam int PAW = $clog2(PROG_DEPTH);

  instr_t           prog  [PROG_DEPTH];  // program memory
  logic [LANES-1:0] state [ROWS];        // state memory: one row per signal bit of the design
  logic [PAW-1:0]   pc;
  logic             bank;                // which row of each flip-flop pair is current

  // ---- Fetch and read ------------------------------------------------------------------------
  instr_t ir;
  assign ir = prog[pc];

  logic [LANES-1:0] a0, a1, a2, a3;
  assign a0 = state[phys_row(ir.src0, cfg_ff_base, bank)];
  assign a1 = state[phys_row(ir.src1, cfg_ff_base, bank)];
  assign a2 = state[phys_row(ir.src2, cfg_ff_base, bank)];
  assign a3 = state[phys_row(ir.src3, cfg_ff_base, bank)];

  // ---- Execute: the lane bank, one 16-to-1 mux per lane, all sharing the truth table --------
  logic [LANES-1:0] y;
  always_comb begin
    for (int i = 0; i < LANES; i++) begin
      y[i] = ir.tt[{a3[i], a2[i], a1[i], a0[i]}];
    end
  end

  // ---- Write: the program writes while busy, the host writes while idle ----------------------
  logic             wr_en;
  logic [AW-1:0]    wr_row;
  logic [LANES-1:0] wr_data;
  always_comb begin
    if (busy) begin
      wr_en   = (ir.op == OP_LUT);
      wr_row  = phys_row(ir.dst, cfg_ff_base, bank);
      wr_data = y;
    end else begin
      wr_en   = row_we;
      wr_row  = phys_row(row_addr, cfg_ff_base, bank);
      wr_data = row_wdata;
    end
  end

  always_ff @(posedge clk) begin
    if (wr_en) state[wr_row] <= wr_data;
  end

  always_ff @(posedge clk) begin
    if (prog_we && !busy) prog[prog_addr] <= prog_wdata;
  end

  assign row_rdata = state[phys_row(row_addr, cfg_ff_base, bank)];

  // ---- Control -------------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy   <= 1'b0;
      done   <= 1'b0;
      error  <= 1'b0;
      pc     <= '0;
      bank   <= 1'b0;
      cycles <= '0;
    end else begin
      done <= 1'b0;
      if (!busy) begin
        if (start) begin
          busy <= 1'b1;
          pc   <= '0;
        end
      end else if (ir.op == OP_EDGE) begin
        bank   <= ~bank;          // every flip-flop's next value becomes its current value
        busy   <= 1'b0;
        done   <= 1'b1;
        cycles <= cycles + 1;
      end else begin
        if (ir.op != OP_LUT && ir.op != OP_NOP) error <= 1'b1;
        if (pc == PAW'(PROG_DEPTH - 1)) begin
          error <= 1'b1;          // no EDGE before the end of program memory: stop
          busy  <= 1'b0;
          done  <= 1'b1;
        end else begin
          pc <= pc + 1'b1;
        end
      end
    end
  end

endmodule

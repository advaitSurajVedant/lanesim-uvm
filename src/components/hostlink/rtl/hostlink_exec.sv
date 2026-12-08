// hostlink_exec: the executor. On the cluster clock it takes commands from the command FIFO in
// order, at most one per clock and only while busy is low, drives the cluster's ports from
// registers, and writes the result of READ and RUN into the return buffer (hostlink_rbuf).
//
// Commands from the command FIFO first go into two registers: head, the next command to issue,
// and spare, the one after it. The executor decides from head. It takes a command from the FIFO
// whenever spare is empty, so exec_cmd_ready is a register and the FIFO's read and the decision
// are in different clocks. Commands still move at one per clock; the cost is 1 clock of latency.
//
//   state   issues                                         leaves when
//   ------  ---------------------------------------------  ---------------------------------------
//   IDLE    WRITE always; READ with a free slot; RUN with  a RUN is taken
//           a free slot and no READ in flight; LOAD with
//           no READ in flight and no WRITE in the last
//           ROW_LAT clocks
//   RUN     nothing. After each done: start again, or      error is high at a done, or the N-th
//           write {31'b0, error, cycles} to the buffer     done has come: back to IDLE
//   RUN0    nothing. Writes {31'b0, error, cycles} for a   at once: back to IDLE
//           RUN of N = 0
//
//   counters  rd_cnt    READs in flight: +1 when one is taken, -1 on row_rvalid. An answer while
//                       rd_cnt is 0 is ignored
//             used      slots reserved in the return buffer: +1 when a READ or a RUN is taken,
//                       -1 when a result leaves the buffer (rbuf_pop). At most RB_DEPTH
//             wr_quiet  clocks left before a LOAD may follow a WRITE (ROW_LAT after each WRITE)
//             boot      clocks left after reset before the first command (ROW_LAT + 1)
//             run_left  starts still to come in this RUN
//
// The cluster answers READs in order, so their results reach the buffer in command order. A RUN
// waits for every READ before it and nothing is issued during a RUN, so a RUN's result is in
// order too.
//
// BUG plants the executor bugs of hostlink_pkg (BUG_DONE, BUG_SLOT, BUG_BARRIER, BUG_EXTRA,
// BUG_NO_STOP). 0 = none.
module hostlink_exec
  import hostlink_pkg::*;
#(
  parameter int                ROW_LAT = 5,    // clocks from row_re to row_rvalid in the cluster
  parameter logic [N_BUGS-1:0] BUG     = '0
) (
  input  logic                clk,           // the cluster clock
  input  logic                rst_n,         // its reset, released in step with it

  // command FIFO, read side
  input  logic                cmdq_valid,
  output logic                exec_cmd_ready,
  input  cmd_t                cmdq_data,

  // return buffer
  output logic                exec_rb_valid,
  output logic [RSP_W-1:0]    exec_rb_data,
  input  logic                rbuf_pop,

  // cluster: load port
  output logic                load_we,
  output logic [KIND_W-1:0]   load_sel,
  output logic [TILE_W-1:0]   load_tile,
  output logic [LADDR_W-1:0]  load_addr,
  output logic [DATA_W-1:0]   load_wdata,

  // cluster: row port
  output logic                row_we,
  output logic                row_re,
  output logic [TILE_W-1:0]   row_tile,
  output logic [ROWF_W-1:0]   row_addr,
  output logic [ROW_W-1:0]    row_wdata,
  input  logic [ROW_W-1:0]    row_rdata,
  input  logic                row_rvalid,

  // cluster: run control and status
  output logic                start,
  input  logic                busy,
  input  logic                done,
  input  logic                error,
  input  logic [31:0]         cycles
);

  localparam int SW = $clog2(RB_DEPTH + 1);    // 0 to RB_DEPTH
  localparam int QW = $clog2(ROW_LAT + 1);     // 0 to ROW_LAT
  localparam int BW = $clog2(ROW_LAT + 2);     // 0 to ROW_LAT + 1

  typedef enum logic [1:0] {S_IDLE, S_RUN, S_RUN0} state_e;

  state_e        state;
  logic [SW-1:0] rd_cnt;
  logic [SW-1:0] used;
  logic [QW-1:0] wr_quiet;
  logic [BW-1:0] boot;
  logic [31:0]   run_left;
  logic          run_last_q;     // run_left was 0 on the clock before
  logic          head_v;         // head holds a command
  cmd_t          head;           // the next command to issue. Datapath: only read under head_v
  logic          head_run0;      // it is a RUN with N = 0. Datapath, as head
  logic          spare_v;        // spare holds a command
  cmd_t          spare;          // the command after head. Datapath: only read under spare_v
  logic          spare_run0;     // it is a RUN with N = 0. Datapath, as spare
  logic          push;           // a command comes from the command FIFO on this clock
  logic          head_load;      // head is empty or issued on this clock: it takes the next one

  logic          slot_free;      // a READ or a RUN can reserve a slot
  logic          no_read;        // no READ in flight
  logic          op_ok;          // the command in the head register may go, busy aside
  logic          take;           // a command is taken on this clock
  logic          take_read, take_run, take_write;
  logic [31:0]   run_n;          // N of the RUN in the head register
  logic          answer;         // a READ's answer arrives on this clock
  logic          run_last;       // this RUN has no start left
  logic          run_stop;       // the RUN ends on this clock
  logic          run_again;      // the RUN starts its next cycle on this clock

  assign slot_free = used < SW'(RB_DEPTH);
  assign no_read   = rd_cnt == '0;
  assign run_n     = head.data[31:0];

  always_comb begin
    case (head.op)
      CMD_WRITE: op_ok = 1'b1;
      CMD_READ:  op_ok = slot_free || BUG[BUG_SLOT];
      CMD_RUN:   op_ok = slot_free && (no_read || BUG[BUG_BARRIER]);
      default:   op_ok = no_read && (wr_quiet == '0);          // LOAD
    endcase
  end

  assign take           = head_v && (state == S_IDLE) && (boot == '0) && !busy && op_ok;
  assign take_read      = take && (head.op == CMD_READ);
  assign take_run       = take && (head.op == CMD_RUN);
  assign take_write     = take && (head.op == CMD_WRITE);
  assign exec_cmd_ready = !spare_v;
  assign push           = cmdq_valid && !spare_v;
  assign head_load      = !head_v || take;

  // A done comes 3 or more clocks after the start before it, so run_left, set or counted down
  // with that start, is already in run_last_q. Only BUG_DONE looks earlier.
  assign answer    = row_rvalid && !no_read;
  assign run_last  = BUG[BUG_DONE] ? (run_left == '0) : run_last_q;
  assign run_stop  = (state == S_RUN) &&
                     ((run_last && (done || BUG[BUG_DONE])) || (done && error && !BUG[BUG_NO_STOP]));
  assign run_again = (state == S_RUN) && done && !run_stop;

  assign exec_rb_valid = answer || run_stop || (state == S_RUN0);
  assign exec_rb_data  = answer ? row_rdata : {31'b0, error, cycles};

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state      <= S_IDLE;
      rd_cnt     <= '0;
      used       <= '0;
      wr_quiet   <= '0;
      boot       <= BW'(ROW_LAT + 1);
      run_left   <= '0;
      run_last_q <= 1'b1;
      head_v     <= 1'b0;
      spare_v    <= 1'b0;
      load_we    <= 1'b0;
      row_we     <= 1'b0;
      row_re     <= 1'b0;
      start      <= 1'b0;
    end else begin
      if (head_load) head_v <= spare_v || push;
      spare_v    <= spare_v ? !head_load : (push && !head_load);
      load_we    <= take && (head.op == CMD_LOAD);
      row_we     <= take_write;
      row_re     <= take_read;
      start      <= (take_run && !head_run0) || run_again;
      rd_cnt     <= rd_cnt + SW'(take_read) - SW'(answer);
      used       <= used + SW'(take_read || take_run) - SW'(rbuf_pop);
      wr_quiet   <= take_write ? QW'(ROW_LAT) : (wr_quiet != '0 ? wr_quiet - QW'(1) : '0);
      boot       <= (boot != '0) ? boot - BW'(1) : '0;
      run_last_q <= run_left == '0;
      case (state)
        S_IDLE: if (take_run) begin
          state    <= head_run0 ? S_RUN0 : S_RUN;
          run_left <= BUG[BUG_EXTRA] ? run_n : run_n - 1'b1;
        end
        S_RUN: begin
          if (run_stop)       state    <= S_IDLE;
          else if (run_again) run_left <= run_left - 1'b1;
        end
        default: state <= S_IDLE;
      endcase
    end
  end

  // head, spare and the port fields. Datapath: they only matter under head_v, spare_v, load_we,
  // row_we or row_re, so they have no reset.
  always_ff @(posedge clk) begin
    if (head_load) begin
      head      <= spare_v ? spare : cmdq_data;
      head_run0 <= spare_v ? spare_run0 : (cmdq_data.data[31:0] == '0);
    end
    if (!spare_v) begin
      spare      <= cmdq_data;
      spare_run0 <= cmdq_data.data[31:0] == '0;
    end
    if (take) begin
      load_sel   <= head.addr[LADDR_W +: KIND_W];
      load_tile  <= head.tile;
      load_addr  <= head.addr[LADDR_W-1:0];
      load_wdata <= head.data;
      row_tile   <= head.tile;
      row_addr   <= head.addr[ROWF_W-1:0];
      row_wdata  <= head.data[ROW_W-1:0];
    end
  end

endmodule

// hostlink_exec: the executor. On the cluster clock it takes one command at a time from the
// command FIFO, drives the cluster's ports, and queues the result of RUN and READ into the result
// FIFO.
//
//   state   waits for                                then
//   ------  ---------------------------------------  ----------------------------------------
//   IDLE    a command, and busy low                  takes it; drives the load port (LOAD), the
//                                                    row port (WRITE, READ) or start (RUN) for
//                                                    one clock. LOAD, WRITE: stays in IDLE
//   READ    row_rvalid                               result = row_rdata
//   RUN     done                                     result = {31'b0, error, cycles}
//   PUSH    room in the result FIFO                  the result is queued; back to IDLE
//
// A result goes into the result FIFO on the clock it arrives if there is room; otherwise it is
// held in PUSH until there is. No command is taken meanwhile, so a full result FIFO stalls the
// link and never loses a result. The cluster is touched only from IDLE and only while busy is
// low, so it is never touched while busy.
//
// BUG plants the executor bugs of hostlink_pkg (BUG_DONE, BUG_DROP). 0 = none.
module hostlink_exec
  import hostlink_pkg::*;
#(
  parameter logic [N_BUGS-1:0] BUG = '0
) (
  input  logic                clk,           // the cluster clock
  input  logic                rst_n,         // its reset, released in step with it

  // command FIFO, read side
  input  logic                cmdq_valid,
  output logic                exec_cmd_ready,
  input  cmd_t                cmdq_data,

  // result FIFO, write side
  output logic                exec_rsp_valid,
  input  logic                rspq_ready,
  output logic [RSP_W-1:0]    exec_rsp_data,

  // cluster: load port
  output logic                load_we,
  output logic [1:0]          load_sel,
  output logic [TILE_W-1:0]   load_tile,
  output logic [9:0]          load_addr,
  output logic [DATA_W-1:0]   load_wdata,

  // cluster: row port
  output logic                row_we,
  output logic                row_re,
  output logic [TILE_W-1:0]   row_tile,
  output logic [10:0]         row_addr,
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

  typedef enum logic [1:0] {S_IDLE, S_READ, S_RUN, S_PUSH} state_e;

  state_e           state;
  logic             take;          // a command is taken on this clock
  logic             answer_now;    // the cluster answers on this clock
  logic [RSP_W-1:0] answer;
  logic [RSP_W-1:0] held;          // a result waiting for room. Datapath: only read in PUSH

  assign exec_cmd_ready = (state == S_IDLE) && !busy;
  assign take           = exec_cmd_ready && cmdq_valid;

  assign answer     = (state == S_READ) ? row_rdata : {31'b0, error, cycles};
  assign answer_now = ((state == S_READ) && row_rvalid) || ((state == S_RUN) && (done || BUG[BUG_DONE]));

  assign exec_rsp_valid = answer_now || (state == S_PUSH);
  assign exec_rsp_data  = (state == S_PUSH) ? held : answer;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state   <= S_IDLE;
      load_we <= 1'b0;
      row_we  <= 1'b0;
      row_re  <= 1'b0;
      start   <= 1'b0;
    end else begin
      load_we <= take && (cmdq_data.op == CMD_LOAD);
      row_we  <= take && (cmdq_data.op == CMD_WRITE);
      row_re  <= take && (cmdq_data.op == CMD_READ);
      start   <= take && (cmdq_data.op == CMD_RUN);
      case (state)
        S_IDLE: if (take) begin
          if (cmdq_data.op == CMD_READ) state <= S_READ;
          if (cmdq_data.op == CMD_RUN)  state <= S_RUN;
        end
        S_READ, S_RUN: if (answer_now) state <= (rspq_ready || BUG[BUG_DROP]) ? S_IDLE : S_PUSH;
        S_PUSH: if (rspq_ready || BUG[BUG_DROP]) state <= S_IDLE;
        default: state <= S_IDLE;
      endcase
    end
  end

  // Port fields and the held result. Datapath: they only matter under load_we, row_we, row_re
  // or in PUSH, so they have no reset.
  always_ff @(posedge clk) begin
    if (take) begin
      load_sel   <= cmdq_data.addr[11:10];
      load_tile  <= cmdq_data.tile;
      load_addr  <= cmdq_data.addr[9:0];
      load_wdata <= cmdq_data.data;
      row_tile   <= cmdq_data.tile;
      row_addr   <= cmdq_data.addr[10:0];
      row_wdata  <= cmdq_data.data[ROW_W-1:0];
    end
    if (answer_now) held <= answer;
  end

endmodule

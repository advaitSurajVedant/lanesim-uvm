// tile_sva: assertions on the tile itself, bound into every lanesim_tile_v0 instance.
//
// They check the host protocol and the rules the tile relies on. A failure is reported as a
// UVM_ERROR, so it shows up in the test's error count instead of stopping the simulation.
module lanesim_tile_sva
  import lanesim_pkg::*;
  import uvm_pkg::*;
#(
  parameter int PROG_DEPTH = 1024
) (
  input logic          clk,
  input logic          rst_n,
  input logic [AW-1:0] cfg_ff_base,
  input logic          prog_we,
  input logic          row_we,
  input logic          start,
  input logic          busy,
  input logic          done,
  input logic          error,
  input instr_t        ir,
  input logic          bank
);
  `include "uvm_macros.svh"

  default clocking cb @(posedge clk); endclocking
  default disable iff (!rst_n);

  logic run_edge, run_lut;
  assign run_edge = busy && ir.op == OP_EDGE;
  assign run_lut  = busy && ir.op == OP_LUT;

  // Host protocol
  a_start_only_when_idle: assert property (start |-> !busy)
    else `uvm_error("TILE_SVA", "start pulsed while the tile was already running")
  a_no_host_writes_while_busy: assert property (busy |-> !row_we && !prog_we)
    else `uvm_error("TILE_SVA", "the host wrote a row or the program while the tile was running")

  // EDGE ends the simulated cycle: next clock the tile is idle, done pulses, the bank has flipped
  a_edge_ends_cycle: assert property (run_edge |=> done && !busy)
    else `uvm_error("TILE_SVA", "EDGE did not end the run")
  a_edge_flips_bank: assert property (run_edge |=> bank != $past(bank))
    else `uvm_error("TILE_SVA", "EDGE did not flip the bank")
  a_bank_only_changes_on_edge: assert property (!run_edge |=> bank == $past(bank))
    else `uvm_error("TILE_SVA", "the bank changed without an EDGE")
  a_done_is_one_pulse: assert property (done |=> !done)
    else `uvm_error("TILE_SVA", "done stayed high for more than one clock")

  // Compiler rules the tile depends on
  a_ff_writes_use_next_bank: assert property (run_lut && ir.dst.addr >= cfg_ff_base |-> ir.dst.nb)
    else `uvm_error("TILE_SVA", $sformatf("a LUT wrote flip-flop row %0d with nb = 0: that would overwrite a current value mid-cycle", ir.dst.addr))
  a_ff_base_even: assert property (!cfg_ff_base[0])
    else `uvm_error("TILE_SVA", "ff_base must be even so flip-flop rows pair up")
  a_no_error_flag: assert property (!error)
    else `uvm_error("TILE_SVA", "the tile raised its error flag (bad opcode or no EDGE)")

  // Every run ends: no program is longer than program memory
  int unsigned run_clocks = 0;
  always_ff @(posedge clk) run_clocks <= busy ? run_clocks + 1 : 0;
  a_run_finishes: assert property (run_clocks < PROG_DEPTH)
    else `uvm_error("TILE_SVA", "the tile has been running longer than its program memory")

  c_cycle_done: cover property (done);
endmodule

bind lanesim_tile_v0 lanesim_tile_sva #(.PROG_DEPTH(PROG_DEPTH)) u_tile_sva (.*);

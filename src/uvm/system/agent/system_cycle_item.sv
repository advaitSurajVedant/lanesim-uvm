// One piece of work for the controller. batch_seq makes these through the factory (the base test
// overrides cycle_item with this class), so a plain design cycle is kind SYS_CYCLE with the
// defaults below. The other kinds come from the system's sequences.
typedef enum {
  SYS_CYCLE,      // one simulated cycle of the design: WRITE the inputs, RUN, READ the outputs
  SYS_LOAD,       // load the compiled design: every LOAD, then WRITE every starting row
  SYS_CMDS,       // the commands in cmds, as they are; the controller predicts every result
  SYS_RESET,      // pulse rst_n, in the way reset_mode says
  SYS_DRAIN       // wait until every result has come back and the reference has caught up
} sys_kind_e;

typedef enum {
  RST_IDLE,       // with nothing in flight
  RST_IN_RUN,     // during a RUN: busy is high
  RST_IN_READS    // with READs in flight
} sys_reset_e;

class system_cycle_item extends cycle_item;
  `uvm_object_utils(system_cycle_item)
  sys_kind_e   kind       = SYS_CYCLE;
  int unsigned n_run      = 0;        // SYS_CYCLE: N of the RUN; 0 = the controller's knobs choose
  bit          compare    = 1'b1;     // SYS_CYCLE: give the rows to the scoreboard (0: a cycle that
                                      // only brings the design and the reference to the same state)
  cmd_t        cmds [$];              // SYS_CMDS
  sys_reset_e  reset_mode = RST_IDLE; // SYS_RESET
  real         reset_ns   = 0.0;      // SYS_RESET: how long rst_n stays low; 0 = 3 periods of the
                                      // slower clock

  function new(string name = "system_cycle_item");
    super.new(name);
  endfunction
endclass

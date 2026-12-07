// What the controller expects for one result, in command order.
class system_expect;
  string       what;                 // the command, for messages
  bit          check;                // compare the whole result with want
  logic [63:0] want;
  bit          is_run;
  int unsigned n, ran;               // RUN: its N, and the cycles it must run
  bit          from_tile;            // RUN: a tile has raised error since the reset
  cycle_result res;                  // an output row of a simulated cycle: goes into res
  int unsigned out_k;                // which output bit
  bit          last;                 // the last output row of that cycle
  bit          compare;              // hand res to the scoreboard when it is complete
endclass

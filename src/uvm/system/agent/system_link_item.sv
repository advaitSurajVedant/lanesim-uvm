// One result the controller checked at the link level, or one it never got, or one it did not
// expect; or (LINK_TILES) the tiles that must have raised error since the last reset, sent as
// rst_n falls and at the end. The design's output rows are not here: they go to the design-level
// scoreboard.
typedef enum {LINK_CHECK, LINK_LOST, LINK_EXTRA, LINK_TILES} link_kind_e;

class system_link_item extends uvm_object;
  `uvm_object_utils(system_link_item)
  link_kind_e  kind = LINK_CHECK;
  string       what;               // the command, for messages
  logic [63:0] got;
  logic [63:0] want;
  bit          is_run;             // the result of a RUN
  int unsigned n;                  // RUN: its N
  int unsigned ran;                // RUN: cycles it must have run (fewer than N after an error)
  bit          from_tile;          // RUN: a tile raised the error (LINK_TILES: want is the tiles)

  function new(string name = "system_link_item");
    super.new(name);
  endfunction
endclass

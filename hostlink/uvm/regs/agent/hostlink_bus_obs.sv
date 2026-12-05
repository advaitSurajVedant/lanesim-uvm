// One thing the bus monitor saw. The scoreboard and the coverage read these, never the pins.
//   BUS_XFER   a transfer ended: its fields, its waits, and the wires in its last clock
//   BUS_CUT    a transfer was cut by a reset before it ended
//   BUS_RESET  rst_n fell; in_push / in_read say what was waiting on the bus
//   BUS_BAD    in a clock of a transfer, bus_ready was not what the wires allow (expect, seen)
typedef enum {BUS_XFER, BUS_CUT, BUS_RESET, BUS_BAD} bus_obs_e;

class hostlink_bus_obs extends uvm_object;
  `uvm_object_utils(hostlink_bus_obs)
  bus_obs_e     kind;
  realtime      t;
  logic [31:0]  addr;
  logic [31:0]  wdata;
  logic [3:0]   wstrb;
  logic [31:0]  rdata;
  int unsigned  waits;
  // the wires between hostlink_regs and hostlink in the clock the transfer ended
  logic         cmd_ready;
  logic         rsp_valid;
  logic [63:0]  rsp;
  // BUS_RESET
  bit           in_push, in_read;
  // BUS_BAD
  bit           expect_ready;

  function new(string name = "hostlink_bus_obs");
    super.new(name);
  endfunction

  function logic [2:0] reg_sel();
    return addr[4:2];
  endfunction
  function bit is_read();
    return wstrb == 4'b0000;
  endfunction
  function bit is_write();
    return wstrb == 4'b1111;
  endfunction

  function string xfer_str();
    string names [8] = '{"CMD0", "CMD1", "CMD2", "STATUS", "RSP0", "RSP1", "0x18", "0x1C"};
    return $sformatf("%s %s%s", is_read() ? "read" : is_write() ? "write" : $sformatf("wstrb %b", wstrb),
                     names[reg_sel()], is_read() ? $sformatf(" = %h", rdata) : $sformatf(" %h", wdata));
  endfunction
endclass

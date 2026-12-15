// One job for the bus agent, the CPU's side of hostlink_regs. It extends the link level's command
// item, so a command item becomes register transfers:
//   BUS_CMD     the command c, in the registers' form f (the sequence fills it, and may set bits
//               above what the machine uses): stores to CMD0, CMD1, CMD2 where c needs a value
//               they do not hold (all_stores: always), then the store to CMD3 that pushes it
//   BUS_RESULT  a result: a load from RSP0, then from RSP1 (only RSP1 if rsp1_only)
//   BUS_ACCESS  one transfer: addr, wdata, wstrb as given
// The driver fills in the answer fields before item_done.
typedef enum {BUS_CMD, BUS_RESULT, BUS_ACCESS} bus_job_e;

class hostlink_bus_item extends hostlink_cmd_item;
  `uvm_object_utils(hostlink_bus_item)
  bus_job_e    job        = BUS_CMD;
  regs_cmd_t   f;                    // BUS_CMD: the fields the program stores
  bit          all_stores = 1'b0;
  bit          rsp1_only  = 1'b0;
  logic [31:0] addr       = '0;
  logic [31:0] wdata      = '0;
  logic [3:0]  wstrb      = '0;

  // answers
  logic [31:0] rdata;                // BUS_ACCESS: bus_rdata
  logic [63:0] result;               // BUS_RESULT: {RSP1, RSP0}
  int unsigned waits;                // clocks with bus_valid high and bus_ready low, all transfers
  int unsigned transfers;            // transfers that ended
  bit          aborted;              // a reset cut it; the transfers after the cut were not made
  int unsigned epoch;                // cfg.resets when its last transfer ended

  function new(string name = "hostlink_bus_item");
    super.new(name);
  endfunction

  function void do_copy(uvm_object rhs);
    hostlink_bus_item r;
    super.do_copy(rhs);
    $cast(r, rhs);
    job = r.job; f = r.f; all_stores = r.all_stores; rsp1_only = r.rsp1_only;
    addr = r.addr; wdata = r.wdata; wstrb = r.wstrb;
  endfunction

  function string convert2string();
    case (job)
      BUS_CMD:    return {"push ", cmd_str(c)};
      BUS_RESULT: return "read a result";
      default:    return $sformatf("access 0x%02h wstrb %b data %h", addr, wstrb, wdata);
    endcase
  endfunction
endclass

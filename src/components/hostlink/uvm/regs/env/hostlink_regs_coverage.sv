// Coverage of the register front-end level (uvm/README.md, Register front-end level), sampled
// from what the bus monitor saw. The link level's covergroups, which this class extends, are
// still sampled from the wires but are not a goal here: the report gives their total apart.
class hostlink_regs_coverage extends hostlink_coverage;
  `uvm_component_utils(hostlink_regs_coverage)
  uvm_analysis_imp_bus #(hostlink_bus_obs, hostlink_regs_coverage) bus_imp;

  // Register x read or write, for transfers with byte enables 0000 or 1111. Every offset is a
  // register; a read of SIZES is one of the bins.
  covergroup cg_access with function sample(regs_e r, bit wr);
    option.per_instance = 1;
    cp_reg: coverpoint r;
    cp_dir: coverpoint wr { bins read = {0}; bins write = {1}; }
    x_reg_dir: cross cp_reg, cp_dir;
  endgroup

  // Every push (a CMD3 write that ends): its op; the kind of a LOAD; the top bit of the row field
  // of a WRITE and of a READ, clear and set; a bit set above what the machine uses in the tile,
  // in the addr in either form, and in the data the push takes from CMD2.
  covergroup cg_push with function sample(cmd_op_e op, int unsigned kind, bit rowf_top,
                                          bit tile_above, bit addr_above, bit data_above);
    option.per_instance = 1;
    cp_op:         coverpoint op;
    cp_kind:       coverpoint kind iff (op == CMD_LOAD) { bins k[] = {[0:(1 << KIND_W) - 1]}; }
    cp_write_top:  coverpoint rowf_top iff (op == CMD_WRITE) { bins clear = {0}; bins set = {1}; }
    cp_read_top:   coverpoint rowf_top iff (op == CMD_READ)  { bins clear = {0}; bins set = {1}; }
    cp_tile_above: coverpoint tile_above { bins set = {1}; }
    cp_load_above: coverpoint addr_above iff (op == CMD_LOAD) { bins set = {1}; }
    cp_row_above:  coverpoint addr_above iff (op != CMD_LOAD) { bins set = {1}; }
    cp_data_above: coverpoint data_above { bins set = {1}; }
  endgroup

  // Clocks a CMD3 write waited for room; clocks an RSP0 or RSP1 read waited for a result.
  covergroup cg_push_wait with function sample(int unsigned n);
    option.per_instance = 1;
    cp_n: coverpoint n { bins none = {0}; bins c1_3 = {[1:3]}; bins c4_up = {[4:$]}; }
  endgroup

  covergroup cg_rsp_wait with function sample(int unsigned n);
    option.per_instance = 1;
    cp_n: coverpoint n { bins none = {0}; bins c1_3 = {[1:3]}; bins c4_up = {[4:$]}; }
  endgroup

  // STATUS as read.
  covergroup cg_status with function sample(logic [1:0] s);
    option.per_instance = 1;
    cp_s: coverpoint s { bins none = {0}; bins result = {1}; bins room = {2}; bins both = {3}; }
  endgroup

  // Byte enables of every transfer: a read, a write, anything else.
  covergroup cg_strb with function sample(int unsigned k);
    option.per_instance = 1;
    cp_k: coverpoint k { bins read = {0}; bins write = {1}; bins partial = {2}; }
  endgroup

  // What was on the bus when rst_n fell.
  covergroup cg_bus_reset with function sample(int unsigned k);
    option.per_instance = 1;
    cp_k: coverpoint k { bins idle = {0}; bins in_push = {1}; bins in_read = {2}; }
  endgroup

  int unsigned xfers = 0;
  logic [REG_W-1:0] cmd2 = '0;           // CMD2 as last stored, for cg_push

  function new(string name, uvm_component parent);
    super.new(name, parent);
    bus_imp      = new("bus_imp", this);
    cg_access    = new();
    cg_push      = new();
    cg_push_wait = new();
    cg_rsp_wait  = new();
    cg_status    = new();
    cg_strb      = new();
    cg_bus_reset = new();
  endfunction

  function void write_bus(hostlink_bus_obs o);
    case (o.kind)
      BUS_XFER: begin
        xfers++;
        cg_strb.sample(o.is_read() ? 0 : o.is_write() ? 1 : 2);
        if (o.is_read() || o.is_write()) cg_access.sample(o.reg_sel(), o.is_write());
        if (o.is_write() && o.reg_sel() == R_CMD2) cmd2 = o.wdata;
        if (o.is_write() && o.reg_sel() == R_CMD3) begin
          sample_push(o.wdata);
          cg_push_wait.sample(o.waits);
        end
        if (o.is_read() && o.reg_sel() inside {R_RSP0, R_RSP1}) cg_rsp_wait.sample(o.waits);
        if (o.is_read() && o.reg_sel() == R_STATUS) cg_status.sample(o.rdata[1:0]);
      end
      BUS_RESET: begin
        cmd2 = '0;
        cg_bus_reset.sample(o.in_push ? 1 : o.in_read ? 2 : 0);
      end
      default: ;
    endcase
  endfunction

  // The fields of a push, by the CMD3 table.
  function void sample_push(logic [REG_W-1:0] w);
    cmd_op_e              op   = cmd_op_e'(w[C3_OP +: $bits(cmd_op_e)]);
    logic [C3_TILE_W-1:0] tile = w[C3_TILE +: C3_TILE_W];
    logic [C3_TILE-1:0]   addr = w[C3_TILE-1:0];
    bit addr_above = op == CMD_LOAD ? (addr[C3_KIND-1:0] >> LADDR_W) != 0 : (addr >> ROWF_W) != 0;
    cg_push.sample(op, addr >> C3_KIND, addr[ROWF_W - 1], (tile >> TILE_W) != 0, addr_above,
                   (cmd2 >> (DATA_W - 2 * REG_W)) != 0);
  endfunction

  function real regs_total();
    return (cg_access.get_coverage() + cg_push.get_coverage() + cg_push_wait.get_coverage() +
            cg_rsp_wait.get_coverage() + cg_status.get_coverage() + cg_strb.get_coverage() +
            cg_bus_reset.get_coverage()) / 7.0;
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COVERAGE", $sformatf({"\n",
      "  register x read or write                                      %5.1f%%\n",
      "  pushes: op, load kind, row field top bit, bits above dropped  %5.1f%%\n",
      "  waits on a push (0, 1-3, 4+)                                  %5.1f%%\n",
      "  waits on a result read (0, 1-3, 4+)                           %5.1f%%\n",
      "  STATUS values (0, 1, 2, 3)                                    %5.1f%%\n",
      "  byte enables (read, write, partial)                           %5.1f%%\n",
      "  reset: idle, in a waiting push, in a waiting read             %5.1f%%\n",
      "  link level's 12 covergroups, not a goal here                  %5.1f%%\n",
      "  coverage          %0.1f%%   over %0d bus transfers"},
      cg_access.get_coverage(), cg_push.get_coverage(), cg_push_wait.get_coverage(), cg_rsp_wait.get_coverage(),
      cg_status.get_coverage(), cg_strb.get_coverage(), cg_bus_reset.get_coverage(), total(),
      regs_total(), xfers), UVM_NONE)
  endfunction
endclass

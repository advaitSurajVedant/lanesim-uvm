// Coverage of the register front-end level (uvm/README.md, Register front-end level), sampled
// from what the bus monitor saw. The link level's covergroups, which this class extends, are
// still sampled from the wires but are not a goal here: the report gives their total apart.
class hostlink_regs_coverage extends hostlink_coverage;
  `uvm_component_utils(hostlink_regs_coverage)
  uvm_analysis_imp_bus #(hostlink_bus_obs, hostlink_regs_coverage) bus_imp;

  // Register x read or write, for transfers with byte enables 0000 or 1111.
  covergroup cg_access with function sample(logic [2:0] r, bit wr);
    option.per_instance = 1;
    cp_reg: coverpoint r {
      bins cmd0   = {0};
      bins cmd1   = {1};
      bins cmd2   = {2};
      bins status = {3};
      bins rsp0   = {4};
      bins rsp1   = {5};
      bins other  = {[6:7]};
    }
    cp_dir: coverpoint wr { bins read = {0}; bins write = {1}; }
    x_reg_dir: cross cp_reg, cp_dir;
  endgroup

  // Clocks a CMD2 write waited for room; clocks an RSP0 or RSP1 read waited for a result.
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

  function new(string name, uvm_component parent);
    super.new(name, parent);
    bus_imp      = new("bus_imp", this);
    cg_access    = new();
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
        if (o.is_write() && o.reg_sel() == 3'd2) cg_push_wait.sample(o.waits);
        if (o.is_read() && o.reg_sel() inside {3'd4, 3'd5}) cg_rsp_wait.sample(o.waits);
        if (o.is_read() && o.reg_sel() == 3'd3) cg_status.sample(o.rdata[1:0]);
      end
      BUS_RESET: cg_bus_reset.sample(o.in_push ? 1 : o.in_read ? 2 : 0);
      default: ;
    endcase
  endfunction

  function real regs_total();
    return (cg_access.get_coverage() + cg_push_wait.get_coverage() + cg_rsp_wait.get_coverage() +
            cg_status.get_coverage() + cg_strb.get_coverage() + cg_bus_reset.get_coverage()) / 6.0;
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COVERAGE", $sformatf({"\n",
      "  register x read or write                                      %5.1f%%\n",
      "  waits on a push (0, 1-3, 4+)                                  %5.1f%%\n",
      "  waits on a result read (0, 1-3, 4+)                           %5.1f%%\n",
      "  STATUS values (0, 1, 2, 3)                                    %5.1f%%\n",
      "  byte enables (read, write, partial)                           %5.1f%%\n",
      "  reset: idle, in a waiting push, in a waiting read             %5.1f%%\n",
      "  link level's 12 covergroups, not a goal here                  %5.1f%%\n",
      "  coverage          %0.1f%%   over %0d bus transfers"},
      cg_access.get_coverage(), cg_push_wait.get_coverage(), cg_rsp_wait.get_coverage(),
      cg_status.get_coverage(), cg_strb.get_coverage(), cg_bus_reset.get_coverage(), total(),
      regs_total(), xfers), UVM_NONE)
  endfunction
endclass

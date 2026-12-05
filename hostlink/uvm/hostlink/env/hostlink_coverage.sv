// Coverage, sampled from what the monitors saw (uvm/README.md, Coverage model).
class hostlink_coverage extends uvm_subscriber #(hostlink_obs);
  `uvm_component_utils(hostlink_coverage)
  hostlink_cfg cfg;

  // Words in each FIFO, every host clock.
  covergroup cg_fill with function sample(int cmdq, int rspq);
    option.per_instance = 1;
    cp_cmdq: coverpoint cmdq {
      bins empty  = {0};
      bins one    = {1};
      bins half   = {DEPTH / 2};
      bins full_1 = {DEPTH - 1};
      bins full   = {DEPTH};
    }
    cp_rspq: coverpoint rspq {
      bins empty  = {0};
      bins one    = {1};
      bins half   = {DEPTH / 2};
      bins full_1 = {DEPTH - 1};
      bins full   = {DEPTH};
    }
  endgroup

  // The clock ratio, f_host : f_cluster, at every command taken.
  covergroup cg_ratio with function sample(ratio_e r);
    option.per_instance = 1;
    cp_ratio: coverpoint r;
  endgroup

  // Every command after every command.
  covergroup cg_cmd with function sample(cmd_op_e op, cmd_op_e prev);
    option.per_instance = 1;
    cp_op:   coverpoint op;
    cp_prev: coverpoint prev;
    x_op_prev: cross cp_op, cp_prev;
  endgroup

  // The tile a WRITE, READ or LOAD names, and the kind of a LOAD.
  covergroup cg_tile with function sample(logic [3:0] tile);
    option.per_instance = 1;
    cp_tile: coverpoint tile { bins t[] = {[0:15]}; }
  endgroup

  covergroup cg_kind with function sample(logic [1:0] sel);
    option.per_instance = 1;
    cp_kind: coverpoint sel { bins prog = {0}; bins ff_base = {1}; bins xchg = {2}; bins xchg_len = {3}; }
  endgroup

  // Stall lengths, in host clocks: the host holding rsp_ready low while a result waits, and the
  // hostlink holding cmd_ready low while a command waits.
  covergroup cg_stall with function sample(int unsigned rsp_len, int unsigned cmd_len);
    option.per_instance = 1;
    cp_rsp: coverpoint rsp_len { bins c1 = {1}; bins c2_7 = {[2:7]}; bins c8_31 = {[8:31]}; bins c32_up = {[32:$]}; }
    cp_cmd: coverpoint cmd_len { bins c1 = {1}; bins c2_7 = {[2:7]}; bins c8_31 = {[8:31]}; bins c32_up = {[32:$]}; }
  endgroup

  // A reset that comes while words are queued, on each FIFO.
  covergroup cg_reset with function sample(bit cmdq_words, bit rspq_words);
    option.per_instance = 1;
    cp_cmdq: coverpoint cmdq_words { bins not_empty = {1}; }
    cp_rspq: coverpoint rspq_words { bins not_empty = {1}; }
  endgroup

  cmd_op_e     prev = CMD_WRITE;
  bit          have_prev = 1'b0;
  int unsigned cmds = 0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_fill  = new();
    cg_ratio = new();
    cg_cmd   = new();
    cg_tile  = new();
    cg_kind  = new();
    cg_stall = new();
    cg_reset = new();
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "hostlink_cfg not set")
  endfunction

  function void write(hostlink_obs t);
    case (t.kind)
      OBS_LEVEL: cg_fill.sample(t.cmdq_words, t.rspq_words);
      OBS_CMD: begin
        cmds++;
        cg_ratio.sample(ratio_of(cfg.vif.host_ns, cfg.vif.cluster_ns));
        if (have_prev) cg_cmd.sample(t.c.op, prev);
        prev      = t.c.op;
        have_prev = 1'b1;
        if (t.c.op != CMD_RUN) cg_tile.sample(t.c.tile);
        if (t.c.op == CMD_LOAD) cg_kind.sample(t.c.addr[11:10]);
      end
      OBS_RSP_STALL: cg_stall.sample(t.len, 0);
      OBS_CMD_STALL: cg_stall.sample(0, t.len);
      OBS_RESET: begin
        cg_reset.sample(t.cmdq_words > 0, t.rspq_words > 0);
        have_prev = 1'b0;
      end
      default: ;
    endcase
  endfunction

  function real total();
    return (cg_fill.get_coverage() + cg_ratio.get_coverage() + cg_cmd.get_coverage() +
            cg_tile.get_coverage() + cg_kind.get_coverage() + cg_stall.get_coverage() +
            cg_reset.get_coverage()) / 7.0;
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COVERAGE", $sformatf({"\n",
      "  fill level of each FIFO (empty, 1, half, full - 1, full)     %5.1f%%\n",
      "  clock ratio (1:4, 1:2, 1:1, 2:1, 4:1, unrelated)              %5.1f%%\n",
      "  command x previous command                                    %5.1f%%\n",
      "  tile named                                                    %5.1f%%\n",
      "  load kind                                                     %5.1f%%\n",
      "  stall lengths (host on results, link on commands)             %5.1f%%\n",
      "  reset while not empty, each FIFO                              %5.1f%%\n",
      "  coverage          %0.1f%%   over %0d commands"},
      cg_fill.get_coverage(), cg_ratio.get_coverage(), cg_cmd.get_coverage(),
      cg_tile.get_coverage(), cg_kind.get_coverage(), cg_stall.get_coverage(),
      cg_reset.get_coverage(), total(), cmds), UVM_NONE)
  endfunction
endclass

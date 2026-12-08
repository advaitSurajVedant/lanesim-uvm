// One thing a monitor saw. The scoreboard and the coverage read these, never the pins.
class hostlink_obs extends uvm_object;
  `uvm_object_utils(hostlink_obs)
  obs_kind_e    kind;
  realtime      t;                 // when
  cmd_t         c;                 // OBS_CMD: the command taken
  logic [63:0]  value;             // OBS_RSP: the result. OBS_RDATA: row_rdata
  logic [KIND_W-1:0] sel;          // OBS_LOAD: load_sel. OBS_WAIT: 0 RUN for a READ, 1 LOAD for a
                                   // READ, 2 LOAD for the quiet window after a WRITE
  logic [TILE_W-1:0] tile;         // OBS_LOAD, OBS_WRITE, OBS_READ
  logic [ADDR_W-1:0] addr;         // OBS_LOAD: load_addr. OBS_WRITE, OBS_READ: row_addr
  logic [DATA_W-1:0] data;         // OBS_LOAD: load_wdata. OBS_WRITE: row_wdata
  logic         error;             // OBS_DONE
  logic [31:0]  cycles;            // OBS_DONE
  int unsigned  len;               // OBS_CMD_STALL, OBS_RSP_STALL: clocks. OBS_READ: READs in
                                   // flight. OBS_RB: results in the return buffer. OBS_RDATA:
                                   // 1 if rst_n was high
  int           cmdq_words;        // OBS_LEVEL, OBS_RESET: words in the command FIFO
  int           rspq_words;        // OBS_LEVEL, OBS_RESET: words in the result FIFO

  function new(string name = "hostlink_obs");
    super.new(name);
  endfunction

  // the cluster port fields, for messages
  function string port_str();
    case (kind)
      OBS_LOAD:  return $sformatf("LOAD kind %0d tile %0d addr %0d word %h", sel, tile, addr, data);
      OBS_WRITE: return $sformatf("WRITE tile %0d row %0d value %h", tile, addr, data[63:0]);
      OBS_READ:  return $sformatf("READ tile %0d row %0d", tile, addr);
      OBS_START: return "START";
      default:   return kind.name();
    endcase
  endfunction
endclass

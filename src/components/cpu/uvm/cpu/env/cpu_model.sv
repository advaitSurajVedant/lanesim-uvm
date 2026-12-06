// The memory-map model, written from src/components/cpu/README.md (Memory map, Transfers, Input
// stream, Reset, Faults). It holds what the cpu must hold: the RAM's words, the status bits,
// value and fault. It knows nothing about the wrapper's RTL and nothing about the core's
// instructions. The input stream holds no state in the cpu: the scoreboard predicts it from the
// stream monitor's report of the same clock.
class cpu_model extends uvm_object;
  `uvm_object_utils(cpu_model)

  logic [31:0] ram [RAM_WORDS];
  logic [2:0]  status = '0;            // {fail, pass, done}
  logic [31:0] value  = '0;
  bit          fault  = 1'b0;

  function new(string name = "cpu_model");
    super.new(name);
  endfunction

  // The region of a word address.
  static function map_region_e region(logic [31:0] addr);
    if (addr[31])                     return MAP_EXT;
    if (addr < 32'(4 * RAM_WORDS))    return MAP_RAM;
    if (addr == 32'h4000_0000)        return MAP_STATUS;
    if (addr == 32'h4000_0004)        return MAP_VALUE;
    if (addr == 32'h4000_0008)        return MAP_IN_DATA;
    if (addr == 32'h4000_000C)        return MAP_IN_STATUS;
    return MAP_NONE;
  endfunction

  // The RAM as a program's hex file has it. Words the file does not give keep their value.
  function void load(string file);
    $readmemh(file, ram);
  endfunction

  // rst_n low: the registers clear, the RAM keeps its words.
  function void reset();
    status = '0;
    value  = '0;
    fault  = 1'b0;
  endfunction

  // The word a read of the RAM or the status registers returns (not for MAP_EXT and the input
  // stream's registers: the scoreboard takes those from the clock's reports).
  function logic [31:0] read(logic [31:0] addr);
    case (region(addr))
      MAP_RAM:    return ram[addr[$clog2(RAM_WORDS)+1:2]];
      MAP_STATUS: return {29'b0, status};
      MAP_VALUE:  return value;
      default:    return '0;
    endcase
  endfunction

  // A write to an internal region, with its byte enables (not for MAP_EXT). A write to IN_DATA
  // or IN_STATUS changes nothing. An unmapped access, read or write, sets fault: see access().
  function void write(logic [31:0] addr, logic [31:0] wdata, logic [3:0] wstrb);
    case (region(addr))
      MAP_RAM: begin
        int unsigned k = addr[$clog2(RAM_WORDS)+1:2];
        for (int b = 0; b < 4; b++) if (wstrb[b]) ram[k][8*b +: 8] = wdata[8*b +: 8];
      end
      MAP_STATUS: if (wstrb[0]) status = wdata[2:0];
      MAP_VALUE: for (int b = 0; b < 4; b++) if (wstrb[b]) value[8*b +: 8] = wdata[8*b +: 8];
      default: ;
    endcase
  endfunction

  // A finished transfer of an internal region: apply it.
  function void access(logic [31:0] addr, logic [31:0] wdata, logic [3:0] wstrb);
    if (region(addr) == MAP_NONE) fault = 1'b1;
    else if (wstrb != '0) write(addr, wdata, wstrb);
  endfunction
endclass

// One end of a run, as the pin monitor saw it: the first rising edge of done or of fault after
// the release of rst_n; with it, which tiles have raised error since the reset (a tile's error
// holds until reset), from the probe.
class lanesim_end extends uvm_object;
  `uvm_object_utils(lanesim_end)
  bit          done, pass, fail, fault;
  logic [31:0] value;
  logic [MAX_TILES-1:0] tile_error;             // bit k: tile k's error at the end
  longint      clocks;                   // host clocks from the release of rst_n to this edge

  function new(string name = "lanesim_end");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("done %0b pass %0b fail %0b fault %0b value %h, tiles in error %b, %0d host clocks after reset",
                     done, pass, fail, fault, value, tile_error, clocks);
  endfunction
endclass

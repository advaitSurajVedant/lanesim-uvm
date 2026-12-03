// Directed: walking one on in (1, 2, 4, 8), reset every 20 cycles.
class acc_walk_stim extends acc_stim;
  function new(string name = "walk"); super.new(name); kind = "walk"; endfunction
  function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
    rst = (cycle % 20 == 0);
    en  = 1'b1;
    in  = 4'(1 << (cycle % 4));
  endfunction
endclass

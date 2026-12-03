// Directed: in = 15 every cycle, the largest input (sum goes down by 1 each time).
class acc_max_stim extends acc_stim;
  function new(string name = "max"); super.new(name); kind = "max"; endfunction
  function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
    rst = 1'b0;
    en  = 1'b1;
    in  = 4'd15;
  endfunction
endclass

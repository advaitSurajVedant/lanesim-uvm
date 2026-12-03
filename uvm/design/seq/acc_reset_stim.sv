// Frequent resets, with en both 0 and 1 while resetting.
class acc_reset_stim extends acc_stim;
  function new(string name = "reset"); super.new(name); kind = "reset"; endfunction
  function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
    rst = chance(35);
    en  = chance(50);
    in  = 4'(rand32());
  endfunction
endclass

// Mostly disabled: sum must hold its value while inputs keep changing.
class acc_hold_stim extends acc_stim;
  function new(string name = "hold"); super.new(name); kind = "hold"; endfunction
  function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
    rst = chance(2);
    en  = chance(25);
    in  = 4'(rand32());
  endfunction
endclass

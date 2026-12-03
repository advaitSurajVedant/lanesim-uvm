// Big inputs, almost always enabled: carries out nearly every cycle.
class acc_overflow_stim extends acc_stim;
  function new(string name = "overflow"); super.new(name); kind = "overflow"; endfunction
  function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
    rst = chance(1);
    en  = chance(95);
    in  = 4'(8 + rand32() % 8);
  endfunction
endclass

// Random everything: the default workload.
class acc_random_stim extends acc_stim;
  function new(string name = "random"); super.new(name); kind = "random"; endfunction
  function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
    rst = chance(3);
    en  = chance(70);
    in  = 4'(rand32());
  endfunction
endclass

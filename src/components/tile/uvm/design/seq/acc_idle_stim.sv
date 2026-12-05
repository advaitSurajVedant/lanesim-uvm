// Directed: never enabled after the first reset: sum must stay 0 whatever in does.
class acc_idle_stim extends acc_stim;
  function new(string name = "idle"); super.new(name); kind = "idle"; endfunction
  function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
    rst = 1'b0;
    en  = 1'b0;
    in  = 4'(rand32());
  endfunction
endclass

// Directed: add 1 every cycle, so sum counts 0, 1, ... 15, 0 and carries once every 16.
class acc_count_stim extends acc_stim;
  function new(string name = "count"); super.new(name); kind = "count"; endfunction
  function void choose(int unsigned cycle, output bit rst, output bit en, output bit [3:0] in);
    rst = 1'b0;
    en  = 1'b1;
    in  = 4'd1;
  endfunction
endclass

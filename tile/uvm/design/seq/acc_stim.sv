// Lane tests. Each picks rst, en and in for one cycle; acc_stim packs them for the tile.
virtual class acc_stim extends lane_stim;
  function new(string name = "acc_stim");
    super.new(name);
  endfunction

  pure virtual function void choose(int unsigned cycle, output bit rst, output bit en,
                                    output bit [3:0] in);

  function in_vec_t next(int unsigned cycle);
    bit rst, en;
    bit [3:0] in;
    in_vec_t v = '0;
    choose(cycle, rst, en, in);
    if (cycle == 0) rst = 1'b1;            // every lane test starts with a reset
    v[IN_rst_LSB]      = rst;
    v[IN_en_LSB]       = en;
    v[IN_in_LSB +: 4]  = in;
    return v;
  endfunction
endclass

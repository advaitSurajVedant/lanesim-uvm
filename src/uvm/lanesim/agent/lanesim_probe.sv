// Backdoor reads of the machine's memories, through the hierarchy. tb_lanesim_top makes one
// object per tile and one for the cluster, each a class in a generate block with the paths in it,
// and puts them in lanesim_cfg. They only read.
virtual class lanesim_probe_tile;
  pure virtual function logic [74:0] prog(int unsigned i);     // program memory word i
  pure virtual function logic [63:0] row(int unsigned phys);   // physical row of the state memory
  pure virtual function logic [9:0]  ff_base();                // the tile's cfg_ff_base port
endclass

virtual class lanesim_probe_cluster;
  pure virtual function logic [29:0] xchg(int unsigned i);     // exchange table entry i
  pure virtual function logic [10:0] xchg_len();               // the table's length
endclass

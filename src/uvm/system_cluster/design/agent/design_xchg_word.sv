// The load word of a copy entry (src/components/cluster/README.md, Loading). xchg.hex keeps each
// entry as the table holds it (cluster_pkg::xchg_entry_t, 30 bits); a LOAD_XCHG carries it with
// each row field and tile at the fixed positions XL_* of cluster_pkg, 0 above the bits used.
// cluster_pkg::xchg_entry takes it back. Used by the design-level driver and by the system
// level's controller.
function automatic logic [cluster_pkg::LW-1:0] design_xchg_word(cluster_pkg::xchg_entry_t e);
  logic [cluster_pkg::LW-1:0] w = '0;
  w[cluster_pkg::XL_ROW +: tile_pkg::RW]                         = e.src_row;
  w[cluster_pkg::XL_TILE +: cluster_pkg::TW]                     = e.src_tile;
  w[cluster_pkg::XL_HALF + cluster_pkg::XL_ROW +: tile_pkg::RW]  = e.dst_row;
  w[cluster_pkg::XL_HALF + cluster_pkg::XL_TILE +: cluster_pkg::TW] = e.dst_tile;
  return w;
endfunction

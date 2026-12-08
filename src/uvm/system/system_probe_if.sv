// system_probe_if: what the tile-error monitor sees inside system_cluster: every tile's error, as
// the tile drives it (before any planted bug), on the cluster clock. tb_system_top assigns it;
// nothing drives a wire inside the DUT.
interface system_probe_if;
  logic [cluster_pkg::MAX_TILES-1:0] tile_error;             // bit k: tile k's error; tiles at or above TILES are 0
endinterface

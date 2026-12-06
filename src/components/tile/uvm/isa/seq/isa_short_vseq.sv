// isa_short_test: programs shorter than the pipeline
class isa_short_vseq extends isa_vseq_base;
  `uvm_object_utils(isa_short_vseq)
  function new(string name = "isa_short_vseq");
    super.new(name);
  endfunction
  task body();
    isa_prog p;
    p = small_prog("edge_only");
    p.edge_();
    p.make_map();
    run_prog(p, 4);
    p = small_prog("nop_edge");
    p.nop();
    p.edge_();
    p.make_map();
    run_prog(p, 3);
    // LUT i reads LUT i - MIN_DIST, the closest legal read, where there is one.
    for (int n = 1; n <= 6; n++) begin
      p = small_prog($sformatf("short_%0d", n));
      for (int i = 0; i < n; i++)
        p.lut(16'h6996 ^ 16'(i * 4099), (i < MIN_DIST) ? in_row(0) : comb(0, i - MIN_DIST),
              in_row(1), ff(2, 0), in_row(3, i % 2), (i == n - 1) ? ff(0, 1) : comb(0, i));
      p.edge_();
      p.make_map();
      run_prog(p, 3);
    end
  endtask
endclass

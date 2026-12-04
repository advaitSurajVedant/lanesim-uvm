// lane_stim: the stimulus of one test in one lane. next() is called once per simulated cycle.
virtual class lane_stim extends uvm_object;
  string       kind = "";     // short name for reports, e.g. "overflow"
  int unsigned seed = 1;      // per-lane seed; never 0

  function new(string name = "lane_stim");
    super.new(name);
  endfunction

  pure virtual function in_vec_t next(int unsigned cycle);

  // xorshift32: a tiny random generator, so every lane replays identically on any simulator.
  function int unsigned rand32();
    seed ^= seed << 13;
    seed ^= seed >> 17;
    seed ^= seed << 5;
    return seed;
  endfunction

  function bit chance(int unsigned percent);
    return (rand32() % 100) < percent;
  endfunction
endclass

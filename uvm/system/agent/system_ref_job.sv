// One simulated cycle for the 64 reference copies: the inputs, held for n clocks, sampled before
// the n-th unless sample is 0.
class system_ref_job;
  in_vec_t     in_vec [LANES];
  int unsigned n;
  bit          sample;
endclass

// Plays a plan on one reference copy: per step, N items with the step's inputs held.
class lanesim_ref_seq extends uvm_sequence #(lanesim_ref_item);
  `uvm_object_utils(lanesim_ref_seq)
  lanesim_plan plan;
  int unsigned copy;

  function new(string name = "lanesim_ref_seq");
    super.new(name);
  endfunction

  task body();
    int unsigned cyc = 0;
    foreach (plan.n[s]) begin
      repeat (plan.n[s]) begin
        lanesim_ref_item it = lanesim_ref_item::type_id::create("it");
        start_item(it);
        it.copy    = copy;
        it.cyc     = cyc++;
        it.step    = s + 1;
        it.in_bits = plan.in_val[s];
        finish_item(it);
      end
    end
  endtask
endclass

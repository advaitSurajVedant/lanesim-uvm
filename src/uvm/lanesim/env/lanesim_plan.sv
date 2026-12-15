// The plan model, written from src/fw/README.md (One step, The generator and the sum, What it
// does), not from main.c. Given an image and a plan (seed, steps, run_max) it gives what the
// firmware must send, and from the reference's outputs what it must report.
//
// The image does not say which input bit a group of input rows feeds (a bit with no rows is left
// out). That comes from the compiled map, cluster_map_pkg (IN_WR_*). A bit with no rows gets no
// draw; the reference gets 0 for it.
// All bits of the op field, as a mask.
localparam hostlink_pkg::cmd_op_e OP_ALL = hostlink_pkg::cmd_op_e'(2'b11);

typedef logic [63:0] lanesim_in_t  [N_IN];    // per input bit: its 64 lanes
typedef logic [63:0] lanesim_out_t [N_OUT];   // per output bit: its 64 lanes

// One command the firmware must send: the command, the fields compared (K1), and where it is from.
typedef struct {
  cmd_t        c;
  cmd_t        m;                        // 1 = compared
  int unsigned step;                     // 0: the load
  string       what;
} lanesim_cmd_t;

class lanesim_plan extends uvm_object;
  `uvm_object_utils(lanesim_plan)
  lanesim_image img;
  int unsigned  seed, steps, run_max;

  // per step, index 0 = step 1
  int unsigned  n[$];                    // the N of its RUN
  int unsigned  total[$];                // simulated cycles since reset at its end
  lanesim_in_t  in_val[$];               // the inputs the reference gets
  logic [63:0]  row_val[$][$];           // the value written to each input row, image order
  int           group_bit[$];            // per group of input rows: its input bit, -1 if not in the map

  // the end, from ends()
  bit           pass;
  int unsigned  end_step;                // the step of code 4; steps for a pass
  logic [31:0]  value;                   // the sum, or {4, step}

  function new(string name = "lanesim_plan");
    super.new(name);
  endfunction

  // The firmware's sum and generator (src/fw/README.md).
  static function logic [31:0] add(logic [31:0] s, logic [31:0] w);
    return (s << 5) + (s >> 27) + w;
  endfunction

  static function logic [31:0] rnd(inout logic [31:0] x);
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    return x;
  endfunction

  // The detail of code 2 for this plan, or 0 if the firmware takes it.
  static function int unsigned bad_plan(int unsigned steps, int unsigned run_max);
    if (steps == 0 || steps > 32'h0FFF_FFFF) return 2;
    if (run_max == 0 || (run_max & (run_max - 1)) != 0) return 3;
    return 0;
  endfunction

  // The sizes word of the machine under test (src/rtl/README.md, lanesim: SIZES), from the sizes
  // the testbench builds lanesim with: its tiles, AW, and the log2 of the program and table
  // depths. The field positions are system_pkg's.
  static function logic [31:0] machine_sizes(int unsigned tiles);
    logic [31:0] w = '0;
    w[SZ_TILES +: SZ_TILES_W] = SZ_TILES_W'(tiles);
    w[SZ_AW +: SZ_AW_W]       = SZ_AW_W'(AW);
    w[SZ_PROG +: SZ_LOG_W]    = SZ_LOG_W'($clog2(PROG_WORDS));
    w[SZ_XCHG +: SZ_LOG_W]    = SZ_LOG_W'($clog2(XCHG_WORDS));
    return w;
  endfunction

  // The firmware's accept rule (src/fw/README.md, What it does) for an image's sizes word s on a
  // machine whose SIZES is m: -1 if it takes the image, else the first reason it refuses it
  // (code 1, detail 2): 0 another tile count, 1 another AW, 2 a program depth above the
  // machine's, 3 a table depth above the machine's, 4 a bit set outside the four fields.
  static function int sizes_case(logic [31:0] s, logic [31:0] m);
    logic [31:0] d = s ^ m;
    if (d[SZ_TILES +: SZ_TILES_W] != 0)                  return 0;
    if (d[SZ_AW +: SZ_AW_W] != 0)                        return 1;
    if (s[SZ_PROG +: SZ_LOG_W] > m[SZ_PROG +: SZ_LOG_W]) return 2;
    if (s[SZ_XCHG +: SZ_LOG_W] > m[SZ_XCHG +: SZ_LOG_W]) return 3;
    d[SZ_TILES +: SZ_TILES_W] = '0;
    d[SZ_AW +: SZ_AW_W]       = '0;
    d[SZ_PROG +: SZ_LOG_W]    = '0;
    d[SZ_XCHG +: SZ_LOG_W]    = '0;
    if (d != 0)                                          return 4;
    return -1;
  endfunction

  // The detail of code 1 for this sizes word on that machine: 2 if the firmware refuses it, else 0.
  static function int unsigned bad_sizes(logic [31:0] s, logic [31:0] m);
    return sizes_case(s, m) >= 0 ? 2 : 0;
  endfunction

  // The input bit an input row feeds: the map's IN_WR_* entry for its tile and field.
  static function int in_bit_of(logic [31:0] row);
    for (int i = 0; i < N_IN_WR; i++)
      if (IN_WR_TILE[i] == int'(lanesim_image::row_tile(row)) && IN_WR_FIELD[i] == lanesim_image::row_field(row))
        return IN_WR_BIT[i];
    return -1;
  endfunction

  // Every step's N, inputs and row values. The plan must be valid (bad_plan() = 0).
  function void make(lanesim_image i, int unsigned s, int unsigned st, int unsigned rm);
    logic [31:0] x;
    int unsigned t = 0;
    img = i; seed = s; steps = st; run_max = rm;
    n.delete(); total.delete(); in_val.delete(); row_val.delete(); group_bit.delete();
    foreach (img.in_rows[k])
      if (img.in_rows[k][31]) group_bit.push_back(in_bit_of(img.in_rows[k]));
    x = seed != 0 ? seed : 32'h2545_F491;
    for (int step = 1; step <= steps; step++) begin
      lanesim_in_t iv = '{default: '0};
      logic [63:0] rv[$];
      logic [31:0] lo = 0, hi = 0;
      int          g = -1;
      foreach (img.in_rows[k]) begin
        if (img.in_rows[k][31]) begin
          lo = rnd(x);
          hi = rnd(x);
          g++;
          if (group_bit[g] >= 0) iv[group_bit[g]] = {hi, lo};
        end
        rv.push_back({hi, lo});
      end
      n.push_back((rnd(x) & (run_max - 1)) + 1);
      t += n[$];
      total.push_back(t);
      in_val.push_back(iv);
      row_val.push_back(rv);
    end
  endfunction

  // The end, from the reference's outputs at the end of every step (outs[s - 1] for step s).
  function void ends(lanesim_out_t outs[$]);
    logic [31:0] sum = 0;
    pass     = 1'b1;
    end_step = steps;
    for (int s = 1; s <= steps; s++) begin
      bit fired = 1'b0;
      foreach (img.out_rows[k]) begin
        logic [63:0] v = k < N_OUT ? outs[s - 1][k] : '0;
        sum = add(add(sum, v[31:0]), v[63:32]);
        if (img.out_rows[k][31] && v != 0) fired = 1'b1;
      end
      if (fired) begin
        pass     = 1'b0;
        end_step = s;
        value    = {4'd4, 28'(s)};
        return;
      end
    end
    value = sum;
  endfunction

  // The commands of the load, then of steps 1 to last, in the order the firmware sends them.
  function void commands(int unsigned last, ref lanesim_cmd_t q[$]);
    q.delete();
    foreach (img.prog[t]) begin
      foreach (img.prog[t][i])
        q.push_back(load(LD_PROG, t, i, img.prog[t][i], $sformatf("LOAD_PROG tile %0d word %0d", t, i)));
      q.push_back(load(LD_FF_BASE, t, 0, DATA_W'(img.ff_base[t]), $sformatf("LOAD_FF_BASE tile %0d", t)));
    end
    foreach (img.xchg_word[i])
      q.push_back(load(LD_XCHG, 0, i, DATA_W'(img.xchg_word[i]), $sformatf("LOAD_XCHG entry %0d", i)));
    q.push_back(load(LD_XCHG_LEN, 0, 0, DATA_W'(img.xchg.size()), "LOAD_XCHG_LEN"));
    foreach (img.init_rows[k]) begin
      logic [31:0] r = img.init_rows[k];
      q.push_back(write(r, r[31] ? '1 : '0, 0, $sformatf("starting row %0d", k)));
    end
    for (int s = 1; s <= last; s++) begin
      lanesim_cmd_t c;
      foreach (img.in_rows[k])
        q.push_back(write(img.in_rows[k], row_val[s - 1][k], s, $sformatf("input row %0d", k)));
      c.c      = '0;
      c.m      = '0;
      c.c.op   = CMD_RUN;
      c.m.op   = OP_ALL;
      c.c.data = DATA_W'(n[s - 1]);
      c.m.data = DATA_W'(32'hFFFF_FFFF);
      c.step   = s;
      c.what   = $sformatf("RUN %0d", n[s - 1]);
      q.push_back(c);
      foreach (img.out_rows[k]) begin
        c.c      = '0;
        c.m      = '0;
        c.c.op   = CMD_READ;
        c.m.op   = OP_ALL;
        c.c.tile = lanesim_image::row_tile(img.out_rows[k]);
        c.m.tile = '1;
        c.c.addr = ADDR_W'(lanesim_image::row_field(img.out_rows[k]));
        c.m.addr = ADDR_W'({ROWF_W{1'b1}});
        c.step   = s;
        c.what   = $sformatf("READ of output %s", out_bit_name(k));
        q.push_back(c);
      end
    end
  endfunction

  local function lanesim_cmd_t write(logic [31:0] row, logic [63:0] v, int unsigned s, string what);
    lanesim_cmd_t c;
    c.c      = '0;
    c.m      = '0;
    c.c.op   = CMD_WRITE;
    c.m.op   = OP_ALL;
    c.c.tile = lanesim_image::row_tile(row);
    c.m.tile = '1;
    c.c.addr = ADDR_W'(lanesim_image::row_field(row));
    c.m.addr = ADDR_W'({ROWF_W{1'b1}});
    c.c.data = DATA_W'(v);
    c.m.data = DATA_W'({64{1'b1}});
    c.step   = s;
    c.what   = what;
    return c;
  endfunction

  // The bits of a copy entry's load word the cluster takes: the low RW bits of each row field and
  // the low TW bits of each tile, at cluster_pkg's positions XL_*.
  static function logic [LW-1:0] xchg_mask();
    logic [LW-1:0] m = '0;
    m[XL_ROW +: RW]            = '1;
    m[XL_TILE +: TW]           = '1;
    m[XL_HALF + XL_ROW +: RW]  = '1;
    m[XL_HALF + XL_TILE +: TW] = '1;
    return m;
  endfunction

  // A LOAD, and the fields the cluster takes for its kind (src/components/cluster/README.md, Loading).
  local function lanesim_cmd_t load(int unsigned kind, int unsigned t, int unsigned a, logic [DATA_W-1:0] w, string what);
    lanesim_cmd_t c;
    c.c      = '0;
    c.m      = '0;
    c.c.op   = CMD_LOAD;
    c.m.op   = OP_ALL;
    c.c.tile = TILE_W'(t);
    c.c.addr = {KIND_W'(kind), LADDR_W'(a)};
    c.c.data = w;
    c.m.addr = {{KIND_W{1'b1}}, LADDR_W'(0)};
    case (kind)
      LD_PROG:     begin c.m.tile = '1; c.m.addr = '1; c.m.data = '1; end
      LD_FF_BASE:  begin c.m.tile = '1; c.m.data = DATA_W'({AW{1'b1}}); end
      LD_XCHG:     begin c.m.addr = '1; c.m.data = DATA_W'(xchg_mask()); end
      default:     c.m.data = DATA_W'({XLW{1'b1}});
    endcase
    c.step = 0;
    c.what = what;
    return c;
  endfunction
endclass

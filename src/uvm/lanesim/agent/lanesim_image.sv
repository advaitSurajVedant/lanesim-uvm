// An image (src/components/compiler/README.md, "The image"): its words, read from image.hex, and
// its sections. The plan model and the scoreboard take what the machine must hold and do from
// here; a sequence changes a word to make a bad image.
class lanesim_image extends uvm_object;
  `uvm_object_utils(lanesim_image)
  string       file;
  logic [31:0] words[$];

  // the sections, from parse()
  bit          ok;                       // every section is where the counts say
  logic [31:0] sizes;                    // the sizes word, in the layout of SIZES (system_pkg::SZ_*)
  int unsigned tiles;                    // its tile count
  logic [IW-1:0] prog[$][$];             // per tile: the instructions
  int unsigned ff_base[$];               // per tile: the first flip-flop row
  logic [LW-1:0] xchg_word[$];           // the copy entries' load words: {destination, source} word
  logic [XW-1:0] xchg[$];                // the same entries as the table holds them (xchg_entry)
  logic [31:0] init_rows[$];             // starting rows  {value, 5'b0, tile, field}
  logic [31:0] in_rows[$];               // input rows     {first, 5'b0, tile, field}
  logic [31:0] out_rows[$];              // output rows    {check, 5'b0, tile, field}, one per output bit
  int unsigned n_init;                   // starting rows: the firmware's first n_init WRITEs
  int unsigned n_in_bits;                // input bits with rows: rows with first = 1
  int          in_bit[int unsigned];     // {tile, field} of an input row -> its group, from 0
  int          out_bit[int unsigned];    // {tile, field} of an output row -> its output bit
  bit          out_check[$];             // per output bit: a check output (fail*)

  function new(string name = "lanesim_image");
    super.new(name);
  endfunction

  // Reads <file>: one 32-bit word per line. 0 if the file cannot be opened.
  function bit load(string f);
    int fd = $fopen(f, "r");
    logic [31:0] w;
    file = f;
    words.delete();
    if (fd == 0) return 1'b0;
    while ($fscanf(fd, "%h", w) == 1) words.push_back(w);
    $fclose(fd);
    parse();
    return 1'b1;
  endfunction

  // A row word's tile and row field: the bits the machine uses, TW and RW.
  static function logic [TW-1:0] row_tile(logic [31:0] row);
    return row[IMG_TILE +: TW];
  endfunction

  static function logic [RW-1:0] row_field(logic [31:0] row);
    return row[IMG_FIELD +: RW];
  endfunction

  // A row word with this tile and row field, the flag 0.
  static function logic [31:0] row_word(logic [TW-1:0] tile, logic [RW-1:0] field);
    logic [31:0] r = '0;
    r[IMG_TILE +: TW]  = tile;
    r[IMG_FIELD +: RW] = field;
    return r;
  endfunction

  // A row's key: {tile, field}, as the commands carry them.
  static function int unsigned key(logic [31:0] row);
    return {row_tile(row), row_field(row)};
  endfunction

  // The word at k, then k + 1; 0 past the end, and ok cleared.
  local function logic [31:0] at(inout int unsigned k);
    if (k >= words.size()) begin
      ok = 1'b0;
      return '0;
    end
    k++;
    return words[k - 1];
  endfunction

  function void parse();
    int unsigned k = 1, n;
    ok = words.size() > 1;
    prog.delete(); ff_base.delete(); xchg_word.delete(); xchg.delete(); init_rows.delete(); in_rows.delete();
    out_rows.delete(); in_bit.delete(); out_bit.delete(); out_check.delete();
    n_in_bits = 0;
    n_init    = 0;
    sizes = at(k);
    tiles = sizes[SZ_TILES +: SZ_TILES_W];
    if (tiles > MAX_TILES) begin ok = 1'b0; return; end
    for (int t = 0; t < tiles; t++) begin
      logic [IW-1:0] p[$];
      n = at(k);
      if (n > PROG_WORDS) begin ok = 1'b0; return; end
      for (int i = 0; i < n; i++) begin
        logic [31:0] w0, w1, w2;
        w0 = at(k);
        w1 = at(k);
        w2 = at(k);
        p.push_back({w2[IW-65:0], w1, w0});     // bits 74:64 in the third word
      end
      prog.push_back(p);
      ff_base.push_back(at(k));
    end
    n = at(k);
    if (n > XCHG_WORDS) begin ok = 1'b0; return; end
    repeat (n) begin
      logic [31:0] src, dst;
      src = at(k);
      dst = at(k);
      xchg_word.push_back(LW'({dst, src}));
      xchg.push_back(cluster_pkg::xchg_entry(xchg_word[$]));
    end
    n_init = at(k);
    if (n_init > MAX_TILES * ROWS) begin ok = 1'b0; return; end
    repeat (n_init) init_rows.push_back(at(k));
    n = at(k);
    if (n > 256) begin ok = 1'b0; return; end
    for (int i = 0; i < n; i++) begin
      logic [31:0] r = at(k);
      if (r[31]) n_in_bits++;
      in_rows.push_back(r);
      in_bit[key(r)] = n_in_bits - 1;
    end
    n = at(k);
    if (n > 256) begin ok = 1'b0; return; end
    for (int i = 0; i < n; i++) begin
      logic [31:0] r = at(k);
      out_rows.push_back(r);
      out_bit[key(r)] = i;
      out_check.push_back(r[31]);
    end
    if (k + 1 != words.size()) ok = 1'b0;
  endfunction

  // The firmware's sum (src/fw/README.md): a rotation left by 5, then an add.
  static function logic [31:0] sum(logic [31:0] ws[$], int unsigned n);
    logic [31:0] s = 0;
    for (int i = 0; i < n; i++) s = (s << 5) + (s >> 27) + ws[i];
    return s;
  endfunction

  // A copy with instruction i of tile t's program replaced by w, and the sum made right again: the
  // firmware loads it as any other image.
  function lanesim_image with_instr(int unsigned t, int unsigned i, logic [IW-1:0] w);
    lanesim_image c = lanesim_image::type_id::create("with_instr");
    int unsigned  k = 2;                 // after the mark and the sizes word
    for (int u = 0; u < t; u++) k += 1 + 3 * prog[u].size() + 1;
    k += 1 + 3 * i;                      // tile t's count, then 3 words per instruction
    c.file  = $sformatf("%s, tile %0d instruction %0d replaced by %h", file, t, i, w);
    c.words = words;
    c.words[k]     = w[31:0];
    c.words[k + 1] = w[63:32];
    c.words[k + 2] = 32'(w[IW-1:64]);
    c.words[c.words.size() - 1] = sum(c.words, c.words.size() - 1);
    c.parse();
    return c;
  endfunction

  // A copy with the sizes word replaced by w, and the sum made right again: the firmware takes or
  // refuses it by its sizes word alone (src/fw/README.md, What it does).
  function lanesim_image with_sizes(logic [31:0] w);
    lanesim_image c = lanesim_image::type_id::create("with_sizes");
    c.file  = $sformatf("%s, sizes word %h", file, w);
    c.words = words;
    c.words[1] = w;
    c.words[c.words.size() - 1] = sum(c.words, c.words.size() - 1);
    c.parse();
    return c;
  endfunction

  // A copy with bit b of word k flipped, the sum left as it was: the firmware must refuse it.
  function lanesim_image flipped(int unsigned k, int unsigned b);
    lanesim_image c = lanesim_image::type_id::create("flipped");
    c.file  = $sformatf("%s, word %0d bit %0d flipped", file, k, b);
    c.words = words;
    c.words[k][b] = ~c.words[k][b];
    c.parse();
    return c;
  endfunction
endclass

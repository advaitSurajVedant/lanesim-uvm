// An image (src/components/compiler/README.md, "The image"): its words, read from image.hex, and
// the sections the sequences and the counters need. The testbench never runs the design: it only
// reads the image's map, and changes a word to make a bad image.
class lanesim_image extends uvm_object;
  `uvm_object_utils(lanesim_image)
  string       file;
  logic [31:0] words[$];

  // the sections, from parse()
  int unsigned tiles;
  int unsigned n_init;                   // starting rows: the firmware's first n_init WRITEs
  int unsigned n_in_bits;                // input bits: rows with first = 1
  int          in_bit[int unsigned];     // {tile, field} of an input row -> its input bit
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

  static function int unsigned key(logic [31:0] row);
    return {row[14:11], row[10:0]};
  endfunction

  function void parse();
    int unsigned k = 1, n;
    in_bit.delete(); out_bit.delete(); out_check.delete();
    n_in_bits = 0;
    tiles = words[k++];
    for (int t = 0; t < tiles; t++) begin
      n = words[k++];
      k += 3 * n + 1;
    end
    k += words[k] + 1;                   // the exchange table
    n_init = words[k++];
    k += n_init;
    n = words[k++];
    for (int i = 0; i < n; i++) begin
      logic [31:0] r = words[k++];
      if (r[31]) n_in_bits++;
      in_bit[key(r)] = n_in_bits - 1;
    end
    n = words[k++];
    for (int i = 0; i < n; i++) begin
      logic [31:0] r = words[k++];
      out_bit[key(r)] = i;
      out_check.push_back(r[31]);
    end
  endfunction

  // The firmware's sum (src/fw/README.md): a rotation left by 5, then an add.
  static function logic [31:0] sum(logic [31:0] ws[$], int unsigned n);
    logic [31:0] s = 0;
    for (int i = 0; i < n; i++) s = (s << 5) + (s >> 27) + ws[i];
    return s;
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

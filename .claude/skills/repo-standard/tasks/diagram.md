# Diagrams

`tools/draw.py` draws `docs/img/<name>.toml` into `docs/img/<name>.svg`. Its header has the
format. `tools/README.md` has the color of each kind. Commit both files.

## Which diagrams a component has

| File | Shows |
|---|---|
| `interface` | The component as one box, what goes in and out |
| `blocks` | The modules inside and what flows between them |
| `tb` or `tb_<env>` | A UVM environment |

The top level has `docs/img/system`: every component as one box. The top-level RTL and its tests
have `docs/img/system_blocks` and `system_tb`.

## Steps

1. Copy the nearest existing `.toml` (`src/components/hostlink/docs/img/blocks.toml` for modules,
   `tb_isa.toml` for an environment, `tools/templates/interface.toml` for a new component).
2. Choose `kind` by meaning, never for looks. `state = "planned"` for what is not built.
3. `tools/draw.py <file.toml>`, then look at the SVG (render it to PNG and read it).
4. Reference it from the README: `![what it shows](docs/img/<name>.svg)`.

## Layout that works

- Flow left to right. Put what the component talks to at the edges as `external`.
- Leave at least 100 px between two blocks if the arrow between them has a label; drop the
  label on a short arrow.
- Two blocks that face each other get a straight arrow by default. Give `@frac` on one end to
  place it; the other end follows.
- A return path goes around with `via = ["y=..."]`, not through a block.
- At most about 8 blocks. Split a bigger picture into `interface` and `blocks`.

A figure the tool cannot draw (stage columns, a clock grid) is a script `docs/img/<name>.py`
that writes `<name>.svg` beside itself and imports its colors from `tools/draw.py`.
`tools/draw.py --all` redraws everything.

# Design reviews

Every large step in the tile's design gets a design review: what was built, how each part works,
why it is built that way, what it costs, what the measurements say, and what comes next. Together
they are the tile's design history. Each one is frozen at the commit it reviews, and the next one
says what changed.

| # | Step | Topic | Status |
|---|---|---|---|
| [001](001-v0-single-cycle-tile/README.md) | v0 | The single-cycle tile: lanes, LUT instruction, flip-flop banks, compiler, UVM checking | Done |
| [002](002-v1-pipeline/README.md) | v1 | The 6-stage pipeline around block RAM: stages, 4 state copies, bypass, EDGE drain, why not deeper; UVM verification | Done |
| [003](003-v2-banked-pipeline/README.md) | v2 | Banked state memory (4x fewer bits), 10 stages, forwarding in RD2/OP/EX; why staggered reads from one RAM don't work; logic depth measured and split | Done |
| 004 | | Timing on an Artix-7 (and an ASIC flow): the clock frequency | Next |

## How a review is put together

1. **Copy the template.** `mkdir docs/reviews/004-timing` and copy
   [TEMPLATE.md](TEMPLATE.md) to `docs/reviews/004-timing/README.md`.
2. **Draw the figures.** `make docs` compiles the design and writes `generated/TOP.md` (TOP is
   the design's top module) in the newest review folder: the instruction mix, the work per
   level, a data-flow graph, the row map, a pipeline preview and the full program. Use
   `DESIGN=...` for another design or `REVIEW=docs/reviews/...` for another folder. Never edit
   these files by hand. The output depends only on the compiled program, so after a compiler
   change, `git diff` on them shows exactly what changed.
3. **Measure.** Every number in a review comes from a command listed in its "Reproduce every
   number" section, so anyone can re-run it.
4. **Write.** Follow the template. For each element say *what* it is, *how* it works (a diagram or
   a few lines of code), *why* it was built that way, and what it *costs*. Put every decision in
   the decision log, with the alternatives it beat.
5. **Commit** the review in its own commit, for example `Add design review 002: pipelining the
   tile around block RAM`.

## Tools

| Tool | Used for | Why |
|---|---|---|
| Markdown | The reviews | Lives next to the code, diffs line by line, and GitHub renders it with no build step |
| `tools/draw.py` | Block diagrams | One set of colors in every diagram; the description is text, so it diffs like code |
| `src/components/compiler/docgen.py` (`make docs`) | Figures of the compiled design | Drawn from `build/<design>/program.json`, so they cannot drift from the compiler |
| Text diagrams in code blocks | Bit fields, memory layouts, lane strips, truth tables | Exact, and readable as plain text |

A review is frozen at its date. File names and paths inside a review are the ones of that time.
Figures a review needs are kept in its own folder, so later changes to the tile do not alter them.

# Design reviews

Every version of the tile gets a design review: what was built, how each part works, why it is
built that way, what it costs, what the measurements say, and what comes next. Together they are
the project's design history. Each one is frozen at the commit it reviews, and the next one says
what changed.

| # | Version | Topic | Status |
|---|---|---|---|
| [001](001-v0-single-cycle-tile/README.md) | v0 | The single-cycle tile: lanes, LUT instruction, flip-flop banks, compiler, UVM checking | Done |
| [002](002-v1-pipeline/README.md) | v1 | The 6-stage pipeline around block RAM: stages, 4 state copies, bypass, EDGE drain, why not deeper; UVM verification | Done |
| [003](003-v2-banked-pipeline/README.md) | v2 | Banked state memory (4x fewer bits), 10 stages, forwarding in RD2/OP/EX; why staggered reads from one RAM don't work; logic depth measured and split | Done |
| 004 | v1, v2 | Timing on an Artix-7 (and an ASIC flow): is v2's clock 1.14x faster? | Next |

## How a review is put together

```mermaid
flowchart LR
  code["code at a commit"] --> run["make compile, regress,<br/>bug-demo, fault-demo"]
  run --> nums["numbers in the review"]
  code --> gen["make docs<br/>docs/scripts/docgen.py"]
  gen --> figs["generated/TOP.md<br/>figures drawn from the program"]
  tmpl["TEMPLATE.md"] --> rev["NNN-name/README.md"]
  nums --> rev
  figs --> rev
```

1. **Copy the template.** `mkdir docs/reviews/003-timing` and copy
   [TEMPLATE.md](TEMPLATE.md) to `docs/reviews/003-timing/README.md`.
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

## Tools, and why these

| Tool | Used for | Why |
|---|---|---|
| Markdown | the reviews | Lives next to the code, diffs line by line, and GitHub renders it with no build step |
| [Mermaid](https://mermaid.js.org/) blocks | block diagrams, flowcharts, sequence diagrams, pies | GitHub draws them in place ([docs](https://docs.github.com/en/get-started/writing-on-github/working-with-advanced-formatting/creating-diagrams)); they are text, so they diff and review like code |
| `docs/scripts/docgen.py` (`make docs`) | figures of the compiled design | Drawn from `build/<design>/program.json`, so they can't drift from the compiler |
| ASCII diagrams in code blocks | bit fields, memory layouts, lane strips, truth tables | Exact, readable as plain text, render everywhere |

**Checking diagrams locally (optional).** GitHub's preview is the real test. To check a Mermaid
block without pushing, paste it into [mermaid.live](https://mermaid.live), or render it with the
Mermaid CLI if Node.js is installed: `npx -p @mermaid-js/mermaid-cli mmdc -i diagram.mmd -o diagram.png`.

**Slides (optional).** A review can be turned into a slide deck when it needs presenting. Its
section headings already work as slide titles. It stays a Markdown file in the repo, which
remains the source of truth.

# READMEs, specifications, test plans

Templates: `tools/templates/README.spec.md`, `README.testplan.md`, `README.tests.md`.
Models: `tile/README.md` (specification), `tile/uvm/README.md` (test plan).

## Where each definition lives

| Thing | Its one home |
|---|---|
| What the system is, how the parts connect | `README.md` |
| Instruction format, row fields, the `bank` bit, memory bank rule, tile ports, tile timing | `tile/README.md` |
| Compiler inputs, output files, design map, row layout | `compiler/README.md` |
| Command format, FIFOs, clock crossing | `hostlink/README.md` |
| How rows move between tiles | `cluster/README.md` |
| How the parts are wired, numbers of the parts together | `rtl/README.md` |
| What is tested, by which test, checked by what; results with dates | the part's `uvm/README.md` or `tests/README.md`; for the parts together `uvm/README.md` |
| Why a design step was taken, measured at that time | `<part>/docs/reviews/NNN-*/` (frozen) |
| What a script does | `tools/README.md` and the script's header |

Before writing a fact, find its home. If it is not this page, write a link.

## The top-level README

One sentence, the system diagram, how it works without formats, the Parts table (part, what it
does, state), the Top level table (`rtl/`, `uvm/`, state), measured numbers with their source,
how to try it. Nothing else about folders, branches or tools used to write it.

## A part's README (its specification)

In this order: one line; state; interface (diagram, port table); what it defines; architecture
(one figure, module table); numbers with the command for each; run it; limits; open
decisions; history or stages.

- **At most two figures:** the interface (outside) and the architecture (inside). Never two
  figures of the same thing.
- **Architecture only.** No worked example of a design, a program or a hazard. A mechanism such
  as hazard handling gets a few sentences under the architecture figure. Examples and
  clock-by-clock traces belong in a design review.

## A test plan

In this order: how correctness is decided; requirements table (#, must, test, coverage,
checked by); planted problems; the environment; assertions; measurements; run it; status
(date, code, result).

## Writing

- Short sentences. Plain words. Numbers with units. A table instead of a paragraph of facts.
- No "v1/v2" for things that exist once. No words about the past in a specification.
- Say what is not built, not run or not known.
- A new name for an old thing breaks rule 1: search for the old name and replace it everywhere.

Finish: `tools/check_repo.py` (links, figures, old names).

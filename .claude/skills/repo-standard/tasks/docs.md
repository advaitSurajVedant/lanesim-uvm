# READMEs, specifications, test plans

Templates: `tools/templates/README.spec.md`, `README.testplan.md`, `README.tests.md`.
Models: `src/components/tile/README.md` (specification), `src/components/tile/uvm/README.md` (test plan).

## Where each definition lives

| Thing | Its one home |
|---|---|
| What the system is, how the components connect | `README.md` |
| Instruction format, row fields, the `bank` bit, memory bank rule, tile ports, tile timing | `src/components/tile/README.md` |
| Compiler inputs, output files, design map, row layout | `src/components/compiler/README.md` |
| Command format, FIFOs, clock crossing | `src/components/hostlink/README.md` |
| How rows move between tiles | `src/components/cluster/README.md` |
| How the components are wired, numbers of the components together | `src/rtl/README.md` |
| What is tested, by which test, checked by what; results with dates | the component's `uvm/README.md` or `tests/README.md`; for the components together `src/uvm/README.md` |
| Why a design step was taken, measured at that time | `src/components/<component>/docs/reviews/NNN-*/` (frozen) |
| What a script does | `tools/README.md` and the script's header |
| A change across components, before it is built: what, cost, order, the owner's decisions | `docs/proposals/<name>.md` |

Before writing a fact, find its home. If it is not this page, write a link.

## The top-level README

One sentence, the system diagram, how it works without formats, the Components table (component, what it
does, state), the Top level table (`src/rtl/`, `src/uvm/`, state), measured numbers with their source,
how to try it. Nothing else about folders, branches or tools used to write it.

## A component's README (its specification)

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

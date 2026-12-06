---
name: repo-standard
description: How this repository is laid out and the steps for each kind of work in it. Use before adding or changing a component, RTL, a UVM testbench or test, software tests, a README, a test plan, a diagram or a script, before committing, and when bringing another repository to the same standard.
---

# Repo standard

Read this page, then only the one task file for the work at hand. Each is a short checklist.

## Rules that always hold

1. **One home per definition.** Define a thing in the component that owns it and link to it from
   everywhere else. Never restate a format, a width or a rule (table in `tasks/docs.md`).
2. **The top-level README treats components as black boxes.** No formats, widths or internals there.
3. **A component is one folder of `src/components/`:** `README.md` (its specification), `rtl/`,
   `uvm/` (test plan: `uvm/README.md`), `docs/`. A software component has its code and `tests/` (test plan: `tests/README.md`).
4. **Every name in a component starts with the component's name:** modules, packages, interfaces, files.
5. **One version of everything.** No `v1` and `v2` side by side. History is in git and in dated
   design reviews.
6. **Diagrams are drawn by `tools/draw.py`.** No Mermaid.
7. **Docs:** short sentences, numbers with units, tables. A result carries its date and the
   command that produced it. What has not been run is said so.
8. **Design decisions are the owner's.** Ask before choosing. Until answered, list them under
   "Open decisions" in the component's README.
9. **A component's `uvm/` tests only that component's RTL;** its neighbours are models or responders in
   the testbench. Tests of components together live in `src/uvm/`, on `src/rtl/`.
10. **The top level is not a component:** `src/rtl/` (`lanesim.sv`, `system.sv`, their `.f` lists, spec
   `src/rtl/README.md`), `src/fw/` (the firmware of `lanesim`, spec `src/fw/README.md`; it builds on
   the cpu's `sw/`), `src/uvm/` (test plan `src/uvm/README.md`), and in the root the `Makefile`
   and `docs/img/system*`. `src/README.md` lists what is in `src/`. The root holds only
   `README.md`, `Makefile`, `docs/`, `tools/`, `src/`.
11. **Static checks first:** `make lint`, `tools/check_repo.py`, `py_compile`,
   `pytest --collect-only`. Run simulations when the owner asks or the stage calls for a result,
   and record each full run in the test plan's Status table with its date.
12. **`make check` must pass before a branch is merged.** A new component needs no change to
   `tools/run_checks.py`: it reads each component's Makefile for the targets it has.

## Task tree

| The work | Read | Scripted step | Before committing |
|---|---|---|---|
| Add a component | `tasks/new-component.md` | `tools/new_component.py <name>` | `tools/check_repo.py` |
| Write or change RTL | `tasks/rtl.md` | | `make lint`, `tools/check_repo.py` |
| Add or change a UVM environment, test, coverage or assertion | `tasks/uvm.md` | | lint the testbench, update the component's `uvm/README.md` |
| Tests for a software component | `tasks/sw-tests.md` | | `pytest --collect-only`, update `tests/README.md` |
| Write or change a README, spec or test plan | `tasks/docs.md` | templates in `tools/templates/` | `tools/check_repo.py` |
| Draw or change a diagram | `tasks/diagram.md` | `tools/draw.py --all` | `tools/check_repo.py` |
| Add a script | `tasks/tool.md` | | `py_compile` or `sh -n` |
| Commit, push, branches | `tasks/git.md` | | |
| Bring another repository to this standard | `tasks/new-repo.md` | | |

## To spend less

- Run a script before reading files: `tools/check_repo.py` lists what is wrong.
- Copy a template or a model file and edit it. Do not write boilerplate from nothing.
- Read one task file, not all of them. Read a README's section, not the whole page.
- For a model of any kind of file, the task file names one. Read that one only.

# Bring another repository to this standard

Ask first: what is the repository for, who will read it, which components does it have.

1. **Inventory.** List folders, scripts, docs, and how each test is run. Read nothing in full
   yet: `git ls-files`, `wc -l`, headers only.
2. **Components.** Propose the component list to the owner (one box each in a system diagram). Wait for a yes.
3. **Copy the kit:** `.claude/skills/repo-standard/`, `tools/draw.py`, `tools/check_repo.py`,
   `tools/new_component.py`, `tools/templates/`, and for RTL `tools/regress.py`, `synth.sh`,
   `depth.py`, `setup_tools.sh`. In `check_repo.py` empty the `STALE` list. In `tasks/docs.md`
   replace the "Where each definition lives" table with this repository's.
4. **Move, do not rewrite.** `git mv` files into `src/components/<component>/rtl`, `.../uvm`, `.../docs`.
   Rename to the component prefix in one commit per component. Lint after each.
5. **One version.** Where two versions sit side by side, keep the current one; the others stay
   in git history. Tag the commits worth returning to.
6. **Specification and test plan per component** from the templates. Move existing text to its one
   home; delete the copies.
7. **Diagrams:** `system`, then `interface` and `blocks` per component.
8. **Top-level README** last, as black boxes.
9. `tools/check_repo.py` until clean. Then, only if asked, run the tests and record the date.

History, authorship, visibility, renames and deletions are the owner's actions. Prepare them,
list them, and wait.

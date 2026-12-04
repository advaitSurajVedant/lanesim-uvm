# Add a part

1. Ask the owner what the part does, what goes in and what comes out. Do not design it alone.
2. `tools/new_part.py <name>` (add `--software` for a part with no RTL). It writes
   `<name>/README.md`, the test plan, `docs/img/interface.toml` and, for hardware, `rtl/<name>.f`.
3. Fill in `<name>/README.md`: one line, why, interface table, open decisions, stages.
   Define only what this part owns. Link to other parts for the rest.
4. Draw `docs/img/interface.toml` (see `diagram.md`).
5. Add one row to the Parts table of the top-level `README.md`, and the part to
   `docs/img/system.toml` if it is a new box in the system.
6. Fill in the test plan's requirements table from the specification, one row per promise.
7. `tools/check_repo.py`, then commit: `<name>: specification and test plan`.

Order of work for a hardware part, one stage per commit or more:
specification, RTL first pass, UVM skeleton with one test, scoreboard and model, tests and
assertions, coverage closure and planted bugs, measurements into the README.

Model: `hostlink/` (specification stage), `tile/` (complete).

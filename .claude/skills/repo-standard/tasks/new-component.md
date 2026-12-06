# Add a component

1. Ask the owner what the component does, what goes in and what comes out. Do not design it alone.
2. `tools/new_component.py <name>` (add `--software` for a component with no RTL). It writes
   `src/components/<name>/README.md`, the test plan, `docs/img/interface.toml` and, for hardware,
   `rtl/<name>.f`, all in `src/components/<name>/`.
3. Fill in `<name>/README.md`: one line, why, interface table, open decisions, stages.
   Define only what this component owns. Link to other components for the rest.
4. Draw `docs/img/interface.toml` (see `diagram.md`).
5. Add one row to the Components table of the top-level `README.md`, and the component to
   `docs/img/system.toml` if it is a new box in the system.
6. Fill in the test plan's requirements table from the specification, one row per promise.
7. `tools/check_repo.py`, then commit: `<name>: specification and test plan`.

Order of work for a hardware component, one stage per commit or more:
specification, RTL first pass, UVM skeleton with one test, scoreboard and model, tests and
assertions, coverage closure and planted bugs, measurements into the README.

Model: `src/components/hostlink/` (specification stage), `src/components/tile/` (complete).

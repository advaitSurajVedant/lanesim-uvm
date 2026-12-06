# Add a script

| The script | Lives in |
|---|---|
| Works for any component (takes the module, file list or binary as an argument) | `tools/` |
| Knows one component's details | That component, beside what it serves |

- Header: one line saying what it does, the usage line, what it reads and writes. That header
  is the documentation; `--help` prints its first line.
- No dependencies beyond the Python standard library and the tools `tools/setup_tools.sh` installs.
- A component's `Makefile` calls it, with a `## help text` on the target, so `make help` lists it.
- Add a row to `tools/README.md` (shared) or to its "What stays in a component" table.
- Check: `python3 -m py_compile <file>` or `sh -n <file>`, then one real run on existing input.

Existing: `setup_tools.sh`, `regress.py`, `coverage.py`, `synth.sh`, `fmax.sh`, `depth.py`, `draw.py`, `new_component.py`,
`check_repo.py`.

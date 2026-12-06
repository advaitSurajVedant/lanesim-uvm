# Tests for a software component

Model: `src/components/compiler/tests/`.

- pytest. `pytest.ini` in the component sets `testpaths = tests` and `pythonpath = .`.
- One file per area: `test_<area>.py`. A test's name says the requirement it checks.
- Builders for inputs live in one helper module (`netgen.py`), not in each test.
- Random cases are parametrized with a fixed seed per case, so a failure names its case.
- A test that needs an outside tool skips itself when the tool is missing.
- Every requirement has an ID (`C1`, `C2`) and a row in `tests/README.md`: ID, must, test.
- What is checked elsewhere goes in "Not tested here" with the place that checks it.
- UVM is for RTL. A component with no RTL is tested in its own language.

Check without running: `python3 -m pytest --collect-only -q`.

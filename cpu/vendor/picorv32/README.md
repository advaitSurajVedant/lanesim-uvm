# PicoRV32, vendored

**Not this repository's work.** PicoRV32 is a RISC-V CPU core written by Claire Xenia Wolf and
maintained by YosysHQ. The two files here are copied byte for byte from upstream and are never
edited.

| | |
|---|---|
| Upstream | https://github.com/YosysHQ/picorv32 |
| Commit | `ef203c2b0a3fb793280f5114941416c425c5b461`, 2026-09-07 |
| Files | `picorv32.v` (the core), `COPYING` (its license) |
| License | ISC, see `COPYING`. Copyright (C) 2015 - 2021 Claire Xenia Wolf |
| Changes | None. `cmp` against the upstream files shows no difference |
| Upstream status | The upstream README at this commit says "This project is no longer under active development" |
| Verified upstream with | riscv-formal (the RISC-V Formal Verification Framework): upstream's CI runs its checks on `picorv32.v` at every push, in the configuration riscv-formal's `cores/picorv32` sets up, not necessarily the one the cpu part uses. Also instruction tests from riscv-tests and a firmware test bench in the upstream repository. Whether CI passed at this commit was not checked from here |

The cpu part ([../../README.md](../../README.md)) instantiates the `picorv32` module from this
file, with its own choice of parameters, and connects its memory interface. Everything else in
`cpu/` is this repository's own.

To update: copy `picorv32.v` and `COPYING` from a new upstream commit, change the commit above,
and run the cpu's tests again.

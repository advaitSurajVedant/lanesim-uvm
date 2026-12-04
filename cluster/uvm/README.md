# cluster test plan

**What the cluster must do, which test will show it, and what will decide pass or fail.**
All testing will be UVM. Nothing is built yet, so every row is planned. The specification is
[../README.md](../README.md).

## How correctness will be decided

| Level | What runs | Compared with | Why that is trusted |
|---|---|---|---|
| Rows | Random programs on every tile and a random exchange table | A model: one instruction-set model per tile, the same one the [tile](../../tile/uvm/README.md) is checked against, plus the copy of every exchange entry | The tile model is already proven against the tile. The copy is one assignment per entry |
| Design | A design split over the tiles by the compiler | 64 copies of the design's own RTL, one per lane | It is the design itself |

## Requirements

| # | The cluster must | Test | Coverage | Checked by |
|---|---|---|---|---|
| C1 | Load a program word, a first flip-flop row, an exchange entry and the table length into the right place | Every test loads through the port | Kind x tile | Scoreboard: every row read back after the run |
| C2 | Write and read a row of the named tile, 3 clocks from `row_re` to `row_rvalid` | Row access to every tile, back to back | Tile x write or read | Scoreboard, assertion on the latency |
| C3 | Start every tile on the same clock and wait for all of them | Programs of different lengths per tile | Which tile ends last; equal lengths | Assertion: no exchange read before every tile has ended |
| C4 | Copy every exchange entry, in order, after the run | Random tables: 0 entries, 1, many, full | Table length; source tile x destination tile | Scoreboard |
| C5 | Stall the exchange when a read and a pending write are for the same tile | Tables that alternate direction between two tiles | Stall seen; stall lengths | Scoreboard, assertion: one access per tile per clock |
| C6 | Keep `busy` high for L + 9 + X + S + C clocks and pulse `done` once | Every test | Run length bins | Assertion |
| C7 | Set `error` for a tile error, and for a tile number at or above `TILES` in a load, a row access or an exchange entry | One test per cause | Each cause | Scoreboard, assertion: `error` stays high |
| C8 | Count finished runs in `cycles` | Every test | | Scoreboard |
| C9 | Run a split design exactly as its RTL | The tile's test design split over 2 and 3 tiles | The design's own coverage | Scoreboard against the 64 RTL copies |

## Do the tests fail when they should?

| Planted problem | Expected |
|---|---|
| The exchange skips its last entry | Scoreboard mismatch on the mailbox row |
| The stall is switched off | The one-access-per-clock assertion fires; a row is lost |
| The exchange starts when the first tile ends, not the last | The wait assertion fires; a stale flip-flop is copied |
| One exchange entry of a split design is flipped to another row | The design-level scoreboard mismatches |

## Measurements

| Number | Source |
|---|---|
| Clocks per simulated cycle for the split design, against one tile | Counted by the UVM driver |
| LUTs, flip-flops and block RAM of the cluster without its tiles | `tools/synth.sh` |

## Status

| Date | Code | Result |
|---|---|---|
| 2026-12-04 | Specification only | Planned. No testbench yet |

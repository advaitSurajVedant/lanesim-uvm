# cluster

**Several [tiles](../tile/README.md) that run one design together, and the connections between them.**

**State: one tile. The cluster is not designed yet.** This page records what the cluster has to
do and the decisions that are still open.

## Why

One tile holds 1,024 rows and 1,024 instructions. A design larger than that has to be split over
several tiles. A signal computed on one tile and read on another then has to travel between them.

## Interface

![The cluster: tiles and what joins them](docs/img/cluster.svg)

| Side | Today (one tile) | With several tiles (to be designed) |
|---|---|---|
| From the [compiler](../compiler/README.md) | One program | One program per tile, and which rows cross between tiles |
| From the host or the [hostlink](../hostlink/README.md) | The tile's own ports | The same operations, with a way to name a tile |
| To the host | Output rows, `done`, `error` | The same, for the whole cluster |

Today "the cluster" is one tile and its ports are the tile's ports.

## What is fixed

| Fact | Source |
|---|---|
| A tile runs one program on its own state memory | [tile](../tile/README.md) |
| Opcodes `0x3` to `0x5` are reserved in the instruction format for later use | [tile](../tile/README.md) |

## Open decisions

Nothing below is decided.

| Decision | Options |
|---|---|
| How a row gets from one tile to another | Send and receive instructions in the program; or a copy step between runs done by the interconnect; or the host copies rows |
| When it travels | During the run, as soon as it is computed; or once per simulated cycle, at `EDGE` |
| Topology | Neighbors only (ring or mesh); a shared bus; a full crossbar |
| How many tiles | A parameter. Limited by block RAM on the FPGA |
| How the compiler splits a design | By level, by module, or by a min-cut partition that keeps crossing rows few |
| How a run starts and ends | One `start` and one `done` for the whole cluster, or per tile |

## Stages

- [ ] 0. Decisions above, then the specification
- [ ] 1. RTL and a smoke test with 2 tiles
- [ ] 2. UVM test plan in `uvm/README.md`, then tests

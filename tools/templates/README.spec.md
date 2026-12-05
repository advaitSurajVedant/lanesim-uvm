# COMPONENT

**ONE LINE: what COMPONENT does, in plain words.**

**State: specification. Nothing built yet.** What will be tested, and how, is in [TESTPLAN](TESTPLAN).

<!-- This page is the specification of COMPONENT: what goes in, what comes out, how it is built.
     Define here only what COMPONENT owns. For anything another component owns, link to that component's page.
     Delete these comments when done. -->

## Why

<!-- The problem, with a measured number if there is one. Two or three sentences. -->

## Interface

![What goes into COMPONENT and what comes out](docs/img/interface.svg)

| Signal | Direction | Bits | Meaning |
|---|---|---:|---|
| | | | |

## Inside

<!-- One architecture figure and one row per module. No second figure of the same thing. -->

| Module | Job |
|---|---|
| `COMPONENT_...` | |

## Numbers

<!-- Every number with the command that produced it. No number without one. -->

| | Value | From |
|---|---:|---|
| | | |

## Run it

```bash
make help
```

## Limits

- 

## Open decisions

<!-- Decisions that are the owner's to make. Do not pick one here. -->

| Decision | Options |
|---|---|
| | |

## Stages

- [ ] 0. Specification
- [ ] 1. RTL first pass and a smoke test
- [ ] 2. UVM skeleton, one passing test
- [ ] 3. Scoreboard and reference model
- [ ] 4. Tests and assertions
- [ ] 5. Coverage closure, planted bugs caught
- [ ] 6. Measurements written into this page

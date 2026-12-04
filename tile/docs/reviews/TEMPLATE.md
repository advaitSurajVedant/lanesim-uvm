# Design review NNN: vX, ONE-LINE TOPIC

<!-- Copy this file to docs/reviews/NNN-short-name/README.md, then run `make docs`.
     Keep prose short: let diagrams, tables and code carry the content. Every number must come
     from a command in section 9. Delete these comments when done. -->

| | |
|---|---|
| **Version** | vX: which files, which tile |
| **Commits reviewed** | `first` to `last` |
| **Date** | YYYY-MM-DD |
| **Status** | What works, measured how. What doesn't yet. |
| **Previous review** | NNN-1: link it as `../NNN-1-name/README.md` |
| **Next review** | NNN+1: topic |
| **Figures drawn from the compiled program** | `generated/TOP.md`, written by `make docs` |

## 1. Summary

<!-- Five bullets: what it is, what it proves, what it costs, what it is not, the decision. -->

## 2. What changed from the previous version

| Before | Now | Why | Effect (measured) |
|---|---|---|---|
| | | | |

## 3. The whole flow in one picture

<!-- Describe the diagram in flow.toml in this folder and draw it: ../../../../tools/draw.py flow.toml -->

![The flow](flow.svg)

## 4. Element by element

<!-- One subsection per element (block of RTL, compiler pass, testbench part), each with:
     What  - one or two sentences
     How   - a diagram, a bit field, a truth table or a few lines of code, on a real example
     Why   - the reasoning and the alternatives
     Cost  - area, clocks, instructions, complexity, what to watch out for -->

### 4.1 Element name

**What.**

**How.**

**Why.**

**Cost.**

## 5. Decision log

| Decision | Chosen | Alternatives | Why | Revisit when |
|---|---|---|---|---|
| | | | | |

## 6. Measurements

| Quantity | Value | Where it comes from |
|---|---:|---|
| | | |

## 7. Limitations and risks

| Limitation | Effect | Plan |
|---|---|---|
| | | |

## 8. Next steps

1. **Next review's topic.** The questions it must answer, and the data from this review that
   bears on them.

## 9. Reproduce every number

```bash
make compile && make isa-regress && make regress
make synth && make depth
make docs
```

## 10. References

1. Author, *Title*, venue, year. [link](https://example.com)

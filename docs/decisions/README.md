# Architecture Decision Records

Architecture Decision Records (ADRs) capture consequential choices, their
context, trade-offs, and validation. They preserve why the system took a
direction without turning mutable implementation documentation into history.

## When to write an ADR

Create an ADR when a decision changes system boundaries, selects a foundational
technology or protocol, establishes a cross-cutting constraint, or is expensive
to reverse. Routine implementation details do not need an ADR.

## Workflow

1. Copy `0000-template.md` to the next four-digit sequence and a short slug.
2. Describe the current context and viable alternatives without rewriting history.
3. Open it as `Proposed`; merge it as `Accepted` with the related change.
4. Record static and runtime validation separately and honestly.
5. Never edit an accepted decision to hide a change. Add a new ADR and mark the
   older record `Superseded` with a link.

Allowed statuses are `Proposed`, `Accepted`, `Rejected`, `Deprecated`, and
`Superseded`. Dates use `YYYY-MM-DD`.

No technology-selection ADRs are asserted at Foundation Stage. The architecture
documents express intended direction; a future implementation stage should add
an ADR when it commits the repository to a concrete choice.

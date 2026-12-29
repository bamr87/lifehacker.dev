<!-- kit: sdlc v0.1.0 · ADR index (UPS-WORK-04, decision D2: law-ai format) -->
# Architecture Decision Records

> Where the hard-to-reverse decisions for lifehacker.dev are recorded, the ADR format, and the index of every record.

This directory records decisions for lifehacker.dev that are hard to reverse: the stack, data model, security model, public interfaces, and any relaxation of a gate. Add an ADR in the same PR as the change it justifies.

## Format

- File name: `NNNN-short-kebab-title.md`, where `NNNN` is a four-digit sequence (`0001`, `0002`, …). Never renumber; a skipped number stays skipped.
- Start from [`0000-template.md`](0000-template.md).
- Required sections: **Status**, **Context**, **Decision**, **Consequences**, **Alternatives considered**, **Supersedes / Superseded by**.
- Status values: `proposed`, `accepted`, `superseded`, `deprecated`. A superseded ADR is never deleted; it links forward to the ADR that replaced it.

## Index

| ID | Title | Status |
| --- | --- | --- |
| 0001 | [Record architecture decisions](0001-record-architecture-decisions.md) | accepted |
| 0002 | [lifehacker.dev holds its sub-agencies' site trees; zer0-CMS is the platform](0002-agencies.md) | accepted |
| 0003 | [An agency is published as a collection of this site, under its own path; Wargames is the first](0003-agencies-as-collections.md) | accepted |
| 0004 | [The agencies are grouped into desks, and a desk carries its own style; 1987, Irony Works and Storybooks are published](0004-agency-departments.md) | proposed |

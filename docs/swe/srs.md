+++
document = "SW-SRS"
revision = "A"
item = "PRD-10"
maturity = "B"
+++

# Software requirements specification

Skein's software requirements (%[SWE-050]), after handbook topic 5.09. They are the chapters of [`docs/swe/requirements/`](requirements/readme.md), written in Skein's own format: each paragraph with a `%req[...]` marker is a requirement, specific and testable, with an ID that never changes or is used again. This page is the specification's front page; the chapters are its body.

## Introduction

Skein keeps a project's requirements, specifications, design and their traceability as plain Markdown in git, and checks and renders them with one program. Its users are engineers and the coding agents that work with them, on their own computers, in CI and on a forge. Its context and the reasons for each part are the [design](design.md).

## The requirements, by chapter

The chapters, and what each covers, are listed in [the requirements' readme](requirements/readme.md): the principles that hold for all of Skein; the project's configuration and schema; items, references and citations; checking; reviewing and approvals; the views (trace, coverage, changes, rendering, the web interface); editing, the language server and the VS Code extension; planning; agents; other repositories; test results; the forge; templates; importing. Each requirement is of the type `req` (`.skein/types/req.toml`), and its status is `implemented` (the default) or `removed`; what the design commits Skein to and the code does not do yet is `planned`.

## Functional, performance and interface requirements

The chapters do not separate requirements by kind; each chapter holds what one part of Skein does, its interfaces included:

- **Users:** the command line (`views`, `editing`), the web interface (`views`), the VS Code extension (`editing`).
- **Other programs:** the language server and the Model Context Protocol (`editing`, `agents`), the forges' APIs and Jama Connect (`forge`), and the files Skein reads and writes (`project`, `items`, `results`, `importing`).
- **Performance:** no requirement sets a time or a size; the same files give the same output, byte for byte (`principle.deterministic`).

## Design and implementation constraints

The principles (`docs/swe/requirements/principles.md`): plain text in git as the only source of truth, no dependence on one forge, one codebase in Zig with nothing fetched, compatibility for existing projects since v0.2.2, and no silent mistakes (%[SWE-184]). Skein has no hardware, operator or safety constraints: it is not safety-critical ([determination](safety-criticality.md)).

## Qualification provisions

Every implemented requirement is verified by test: the tests that check it cite it (`// req:` and its ID, in the test files under `src/` and those of the VS Code extension), and `skein coverage --profile implemented` lists any without one. The two verified by inspection are listed in the [assurance analyses](sa-analyses.md). The [traceability](traceability.md) page shows each requirement with its design component and its tests.

## Higher-level requirements

Skein is part of no system, so no system requirement is above its requirements: they come from its [design](design.md) and from emanspeaks's decisions, which a requirement records where it comes from one (`emanspeaks, 2026-11-29, #336`). The trace up that class C asks for is therefore empty.

## Rationale, assumptions and limitations

A requirement says what Skein does; the design says why. Where the code and a requirement disagree, the requirement wins: the code is fixed, or the requirement is, when the design, a decision or a principle shows its wording to be wrong. A change to a requirement is made by the pull request that changes the behavior, and merging it accepts the change (%[SWE-053]).

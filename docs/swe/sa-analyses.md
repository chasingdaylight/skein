+++
document = "SA-ANALYSES"
revision = "A"
+++

# Software assurance analyses

The analyses of requirements, design, source code and testing (handbook topics 5.21, 5.22, 5.23 and 5.26). Skein has no assurance organization of its own ([assurance plan](sap.md)): its analyses are the automated checks that run on every change, and the review of each release. Each finding is a GitHub issue, or is listed here with its status.

## Requirements analysis

- **What:** the requirements of `docs/swe/requirements/`, on every change, with `skein check` and `skein coverage` (Skein, the version being built).
- **Techniques:** each requirement held to its schema (its ID, status and links), every reference and link checked to lead to an item, every removed requirement kept as a tombstone; traceability gaps counted both ways (requirements without a test, requirements without a design component, components without code).
- **Assessment:** every requirement is well formed and traced to the design; all but two are cited by a test.
- **Findings:** `principle.compatible` and `principle.one-codebase` have no test that cites them. Both are properties of the way Skein is changed and built rather than of what it does, and are verified by inspection: the first by the review of each release's notes for breaking changes, the second by CI's builds, which fetch nothing. Status: accepted, verified by inspection.

## Design analysis

- **What:** the [design](design.md): its components, each with the requirements it satisfies and the code that implements it.
- **Assessment:** every requirement is satisfied by a component and every component cited by its main source files; the design is reviewed when a pull request changes `docs/swe/design.md`.

## Source code quality analysis

- **What:** all code, on every change: the Zig compiler with its safety checks in the test build, `zig fmt`, and for the VS Code extension the TypeScript compiler and `npm audit`; in CI, the analyzers of the [coding standard](coding-standard.md) and the code coverage of the Zig code ([test plan](stp.md)).
- **Not done:** no measure of complexity, and no code coverage target yet (TLR-004), a departure recorded in the [Requirements Mapping Matrix](rmm.md).

## Test analysis

- **What:** the tests, on every change and in CI on five platforms; the citations of the requirements they check.
- **Assessment:** every implemented requirement but the two above has a test; the tests pass on every platform before a release ([test report](test-report.md)).

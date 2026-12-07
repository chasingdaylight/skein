+++
document = "SW-SAP"
revision = "A"
item = "PRD-27"
maturity = "B"
+++

# Software assurance plan

The plan of software assurance and software safety for Skein (%[SWE-022]), after handbook topics 5.17 and 8.51.

Skein has no software assurance organization: a project of one maintainer cannot have one independent of its development. Assurance is therefore built into the way changes are made and checked, and done by cross-review between the two who make them: at each release, emanspeaks reviews the changes the coding agents made, and an agent reviews the changes emanspeaks made, so that no change is reviewed only by its author. An agent's review files its findings as issues; it records no review or approval in Skein, which are emanspeaks's (%[agents.instructions]). That the assurance is not independent of the project is its main departure from NASA-STD-8739.8B (TLR-001 in the [Requirements Mapping Matrix](rmm.md)); the assurance organization's own mapping matrix records, task by task, what is done in its place.

## Activities and methods

- **Requirements:** `skein check` holds every requirement to its schema, its links and its references, and `skein coverage` lists those without a test (`docs/swe/requirements/`); both run before every landing and in CI. A requirement changes in the pull request that changes the behavior.
- **Design:** every requirement is satisfied by a component of the [design](design.md), and every component cited by its code; `skein coverage` counts both.
- **Code:** the Zig compiler's checks, with the tests built in its safety-checked mode (overflow, bounds, use of undefined values); `zig fmt`; the coding rules of the repository's `CLAUDE.md`; `npm audit` and the TypeScript compiler for the VS Code extension.
- **Tests:** each release's tests on every platform, and their results in CI ([test report](test-report.md)).
- **Reviews:** each pull request into `dev` by its author, against the checks; each release by cross-review: the agents' changes by emanspeaks, emanspeaks's by an agent; GitHub Copilot reviews the pull requests emanspeaks asks it to ([peer reviews](peer-reviews.md)).
- **Audits:** the release checks of the [configuration management plan](scmp.md).

## Roles, resources and organization

emanspeaks holds the roles of the software assurance organization and of the Safety and Mission Assurance Technical Authority for Skein. The tools are those of the [development plan](sdp.md): Skein itself, Zig, GitHub Actions.

## Safety-criticality and classification

Skein is class C ([classification](classification.md)) and not safety-critical ([determination](safety-criticality.md)), both determined by emanspeaks; there is no independent assessment of either.

## Software assurance requirements mapping matrix

The tasks of NASA-STD-8739.8B for class C, and how each is carried out or why it is not, are the [assurance mapping matrix](sa-rmm.md), built from the project's [Requirements Mapping Matrix](rmm.md).

## Metrics, issues and reporting

The measurements are those of the [metrics](metrics.md); issues found by any check or review become GitHub issues ([problem reports](problem-reports.md)); the [assurance status](sa-status.md) is kept current rather than written per period.

## Software safety

None: Skein has no safety-critical software, and needs no [safety plan](safety-plan.md) beyond saying so.

+++
document = "SW-SDP"
revision = "A"
item = "PRD-01"
maturity = "B"
+++

# Software development and management plan

How Skein is made, for its whole life cycle (%[SWE-013]), after handbook topic 5.08. As a project of one maintainer allows (topic 7.18), this plan holds the life cycle, the reviews, the schedule and the training; configuration management, assurance and maintenance have plans of their own, short ones: [configuration management](scmp.md), [assurance](sap.md), [maintenance](maintenance-plan.md).

## Organization and authority

Skein is developed by one maintainer, emanspeaks, with coding agents. emanspeaks owns the repository and decides the design ([`docs/swe/design.md`](design.md)), the requirements and what each release holds; he merges each release. The agents (Claude Code, acting on GitHub as the organization's app) do most of the changes: they take the issues in the order of the Roadmap, write the code, the tests and the documents, and land their changes on `dev`, by the rules of the repository's `CLAUDE.md`. Where the code and a requirement disagree, the requirement wins; what no requirement, decision or principle settles goes to emanspeaks as a question on an issue.

There is no NASA Center, safety and mission assurance organization, IV&V provider or supplier. The roles the NPR gives them, and the requirements that need them, are recorded in the [Requirements Mapping Matrix](rmm.md) as held by emanspeaks, or as not met, with the reason.

## Classification and tailoring

Class C, not safety-critical ([classification](classification.md), [determination](safety-criticality.md)). The requirements of NPR 7150.2D that bind such a project are the template's `class` profile: `skein coverage` counts the rows of the Requirements Mapping Matrix they need, and the matrix records how each is met, tailored or not met (%[SWE-125]).

## Engineering environment

- **Languages and builds:** the program, its build and its tools are Zig, built with the pinned official release (0.17.1); nothing is fetched at build or run time, and the program has no dependency outside Zig's standard library. The VS Code extension is TypeScript, bundled by esbuild, on Node.js 24. The documentation site is a Zig package of its own, with Zine as its one fetched dependency. Scripts are bash.
- **Platforms:** Linux, macOS and Windows, on x86-64 and ARM64, and WebAssembly for the static site's edit mode.
- **Continuous integration:** GitHub Actions (`.github/workflows/ci.yml`), which builds and tests on five platforms, lints, packages, signs and releases, on GitHub's hosted runners.
- **Linters:** `zig fmt`, markdownlint and cspell, their versions pinned in `.github/workflows/linters.sh`.
- **Records:** git on GitHub (`chasingdaylight/skein`): the code, the documents, the requirements and their records; the issues, pull requests and the Roadmap project.
- **Off-the-shelf and open source software** (%[SWE-027]): the Zig compiler and standard library; mermaid.js, copied into `vendor/` as a fork Skein maintains, with its origin and license; Zine, for the site; the extension's npm packages, checked by `npm audit` in CI. Code taken from another project is read before it goes in, recorded with its origin and license, and updated only by a reviewed change.

## Work breakdown, cost and schedule

The work is the repository's issues, each one task landed in one pull request, in the order of the [Skein Roadmap](https://github.com/orgs/chasingdaylight/projects/1) project: its first row not done is next. Each issue is in the milestone of the release it goes into. There is no budget and no staff to plan: the [estimates](estimates.md) say what is estimated instead (%[SWE-015], %[SWE-016]). The actuals are tracked against the plan (%[SWE-024]) in the Roadmap's status of each issue, the milestones' progress and the releases, and measured as the [metrics](metrics.md) say.

## Life cycle and milestones

Incremental: each release is an increment, built from issues.

1. An issue states the task; a design question goes to emanspeaks first, and a change to the design is a pull request that changes `docs/swe/design.md`.
2. The change is made on a branch from `dev`, with its requirement, its tests and its documents in the same pull request, and lands on `dev` once the checks pass on it ([test plan](stp.md)).
3. The standing pull request from `dev` to `main` gathers the release; each merge into `dev` reruns CI on it.
4. emanspeaks reviews and merges it; CI then tags, publishes and begins the next version ([configuration management](scmp.md)).

The milestones at which progress is reviewed (%[SWE-037]) are the releases, each a version (`v0.3.0`) with its GitHub milestone, closed by the release. The NPR's life-cycle reviews are tailored to them: [reviews](reviews.md) says how.

## Verification and validation

- **Requirements:** each of `docs/swe/requirements/` is cited by the tests that check it (`// req:`); `skein check` and `skein coverage` on Skein's own repository say whether they hold together.
- **Tests:** `zig build test` on every platform, the extension's unit tests, and Skein checking itself, in CI and before every landing ([test plan](stp.md), [procedures](test-procedures.md), [report](test-report.md)).
- **Peer review:** every change is a pull request; the release is reviewed as a whole by emanspeaks ([peer reviews](peer-reviews.md)).
- **Validation:** Skein is used where it is meant to be: on its own project, on Cesium's specification, and on the example projects, which every build of the site renders; projects that use Skein report what it gets wrong as issues.

## Quality, safety, security and privacy

Quality is held by the principles of the design (`principle.no-silent-mistakes` and the rest) and the coding rules of `CLAUDE.md`. Skein has no safety-critical software. Security (%[SWE-156]): the program fetches nothing and runs nothing it was not built with; the files of a release are summed, signed and attested, and the programs code-signed for Windows and macOS; `skein serve` for a team signs people in through the forge and keeps no passwords. The security risks are in the [risks](risks.md).

## Suppliers

No software is acquired from suppliers (%[SWE-039], %[SWE-040], %[SWE-042] do not apply as such): the code is written in the repository, in the open, by the maintainer and the coding agents, which are tools of the project and whose work is reviewed as anyone's is.

## Configuration management, peer reviews and metrics

[Configuration management](scmp.md), [peer reviews](peer-reviews.md), [metrics](metrics.md).

## Risk management and training

The software risks are in the [risks](risks.md) (%[SWE-086]). Training (%[SWE-017]) is the repository's own documentation: the [user manual](user-manual.md) for users, `CLAUDE.md` and the skills under `.claude/skills/` for the coding agents, which read them before each task; mistakes made more than once are written down there.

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
- **Continuous integration:** GitHub Actions (`.github/workflows/ci.yml`), which builds and tests on five platforms, lints, packages, signs and releases, on GitHub's hosted runners. While the repository variable `MACOS_ARM64_RUNNER` or `MACOS_X64_RUNNER` is on, the macOS test leg it names runs on emanspeaks's Mac minis instead, as self-hosted runners, for the hours when GitHub's are not handed out.
- **Linters:** `zig fmt`, markdownlint and cspell, their versions pinned in `.github/workflows/linters.sh`.
- **Records:** git on GitHub (`chasingdaylight/skein`): the code, the documents, the requirements and their records; the issues, pull requests and the Roadmap project.
- **Tools:** below, each with its validation and acceptance (%[SWE-136]).
- **Off-the-shelf and open source software** (%[SWE-027]): the components below, which ship in Skein or in its extension. Code taken from another project is read before it goes in, recorded with its origin and license, and updated only by a reviewed change.

### Tools

A tool that builds or checks what Skein ships is validated: its output is checked against what is expected, at the version pinned, on every change, and again in the pull request that pins a new version. A tool that only supports the work is validated by use. emanspeaks accepts each tool for its use (2026-12-11); the acceptance holds for later versions whose validation passes in the pull request that pins them, and a new major version or a new use is accepted again. A tool added comes with its row here and its validation, in the pull request that brings it in.

| Tool | Version, pinned in | Use | Validation |
| --- | --- | --- | --- |
| Zig: compiler, build system, standard library | 0.17.1: `build.zig.zon`, `ZIG_VERSION` of the workflows, installed by `setup-zig` pinned to a commit | builds the program, its tests and the site | the test suite and the examples, on five platforms, in CI |
| Node.js | 24: `NODE_VERSION` of the workflows | builds and tests the VS Code extension | the extension's unit tests |
| esbuild, TypeScript | `editors/vscode/package-lock.json` | bundle and type-check the extension | the extension's tests, which run the bundle |
| kcov | v44: `KCOV_VERSION` and `KCOV_COMMIT` of the Coverage job in `ci.yml`, built from that commit | code coverage of the Zig code ([test plan](stp.md)) | each run first on `.github/coverage/known.zig` in CI (`.github/workflows/coverage.sh`), where it must report the lines marked run as run and those marked not run as not, and `codestyle --coverage` the one function no test compiles |
| The coding standard's analyzers: codestyle, ziglint, zwanzig, zlint | `.github/workflows/analyzers.sh`: ziglint's release with its sum, zwanzig's and zlint's commits; codestyle with the code | static analysis ([coding standard](coding-standard.md)) | each run first on `.github/analyzers/faults.zig` in CI, where it must report every rule `expected.txt` lists for it; codestyle's unit tests |
| Signing and attestation: Azure Artifact Signing, Apple's `codesign` and notary, GPG, GitHub's attestations | the actions pinned to commits in `ci.yml` | sign and attest the released files | the physical configuration audit of each release ([configuration management plan](scmp.md)) |
| The coding agents: the Claude models, through Claude Code | the model, in each commit's `Co-Authored-By` | write code, tests and documents | generators, accepted as a family (emanspeaks, 2026-12-11); their output is verified as anyone's ([configuration management plan](scmp.md), generated code) |

Validated by use: markdownlint and cspell (`.github/workflows/linters.sh`), `npm audit`, git, GitHub (issues, pull requests, Actions and its hosted runners, by their image's version), the actions that check out, upload and download files, Zine, which builds the documentation site and not the program, and Skein on its own project, which its tests verify.

### Components

The software of others that ships in Skein's program or its extension (%[SWE-027]). Each is pinned, recorded with its origin and license, and tested to the level of the code Skein develops for the same use (%[SWE-211]): through the tests of the requirements that use it, and the checks named below. Its defects are watched (%[SWE-203]): `tools/agent/components.sh` lists, for the release review, the advisories that name the versions pinned and the newer releases, whose notes the reviewer reads for a fix that reaches Skein; such a defect becomes an issue labeled `upstream`, with its workaround. A component added comes with its row here, in the pull request that brings it in: each release's software bill of materials (`skein-vVERSION.spdx.json`, SPDX 2.3, written by `tools/sbom` from the files named below) lists them, and is refused, as the tests are, when a component and this table do not match (%[release.sbom]).

| Component | Version, pinned in | License | Requirements it serves | Tested by | Support |
| --- | --- | --- | --- | --- | --- |
| Zig's standard library | 0.17.1, with the compiler (tools, above) | MIT | every requirement of the program: it is its only library, and only the parts Skein calls are compiled in | the test suite, on five platforms, in CI; again in the pull request that pins a newer Zig | Zig's releases; no advisories are published, so a newer release's notes are read |
| mermaid.js | `vendor/mermaid/VERSION`, the npm release, checked against the registry's hash (`vendor/README.md`) | MIT | the diagrams of rendered pages: graphs, the Gantt chart, the burn and measure charts | `tools/mermaid/check.sh`, a page with each kind of diagram Skein writes, drawn in a browser, in CI and in each mermaid-updates pull request | the npm releases, and GitHub's advisories |
| `vscode-languageclient`, with what it brings: `vscode-languageserver-protocol`, `vscode-jsonrpc`, `minimatch` (overridden to a fixed version), `semver` and theirs | `editors/vscode/package.json` and its lock file (`npm ls --omit=dev` lists them) | MIT; `minimatch` BlueOak-1.0.0, `semver` ISC | the extension's connection to `skein lsp` (`vscode.server` and every view) | the extension's unit tests and the server's protocol tests; `npm audit` in CI | the npm releases, and GitHub's advisories |

## Work breakdown, cost and schedule

The work is the repository's issues, each one task landed in one pull request, in the order of the [Skein Roadmap](https://github.com/orgs/chasingdaylight/projects/1) project: its first row not done is next. Each issue is in the milestone of the release it goes into. There is no budget: the work to v1.0.0 is planned with Skein's own planning, in `docs/swe/plan.tjp`, and the [estimates](estimates.md) give the forecast of its cost and schedule (%[SWE-015], %[SWE-016]). The actuals are compared with the forecast at each release, and tracked between releases in the Roadmap's status of each issue and the milestones' progress (%[SWE-024]), and measured as the [metrics](metrics.md) say.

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

No software is acquired from suppliers (%[SWE-039], %[SWE-040], %[SWE-042] do not apply as such): the code is written in the repository, in the open, by the maintainer and the coding agents, which are generators of the project (the [configuration management plan](scmp.md), generated code) and whose work is reviewed as anyone's is.

## Configuration management, peer reviews and metrics

[Configuration management](scmp.md), [peer reviews](peer-reviews.md), [metrics](metrics.md).

## Risk management and training

The software risks are in the [risks](risks.md) (%[SWE-086]). Training (%[SWE-017]) is the repository's own documentation: the [user manual](user-manual.md) for users, `CLAUDE.md` and the skills under `.claude/skills/` for the coding agents, which read them before each task; mistakes made more than once are written down there.

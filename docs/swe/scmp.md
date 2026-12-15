+++
document = "SW-SCMP"
revision = "A"
item = "PRD-05"
maturity = "B"
+++

# Software configuration management plan

How Skein is kept under configuration management (%[SWE-079]), after handbook topic 5.06. Everything is in one git repository, `chasingdaylight/skein` on GitHub; baselines are its release tags, and changes are its commits and pull requests.

## Organization and responsibilities

emanspeaks is the configuration manager: he alone merges a release into `main`. The coding agents make changes on branches and land them on `dev` by the procedure below (`tools/agent/land.sh`). CI (`.github/workflows/ci.yml`) builds, tags and publishes every release; nothing is tagged or published by hand. The rules are the repository's `CLAUDE.md`, under "Git".

## Identification

The configuration items (%[SWE-081]) are the files of the repository, at a commit:

- the program (`src/`, `build.zig`, `build.zig.zon`), its templates (`templates/`) and their standards' text;
- the VS Code extension (`editors/vscode/`) and the GitHub Action (`action.yml`, `.github/actions/`);
- the documents (`docs/`, among them the requirements and these plans) and Skein's own project (`.skein/`);
- the tests (the `_test/` folders, `editors/vscode/test/`), the examples (`examples/`), the site (`site/`), the tools (`tools/`), the copied code (`vendor/`), and CI (`.github/`).

A release is named by its version, `MAJOR.MINOR.PATCH`, stated in `build.zig.zon`, the extension's `package.json`, `package-lock.json` and changelog; `.github/workflows/version.sh` lists every place that states it and checks they agree. A version that breaks what existing records, configuration or commands rely on is a minor one before 1.0. The tag `vX.Y.Z` marks the commit released. An item of Skein's own project is named by its ID, which is never changed or used again.

## Change control

Every change is requested and tracked as an issue (%[SWE-080]) and made in a pull request:

1. A branch from `dev`, for one issue.
2. The change, with the requirement it changes (`docs/swe/requirements/`), its tests and its documents, in the same pull request; a change to the design changes `docs/swe/design.md`.
3. The checks of the [test plan](stp.md), run before the change lands; the pull request says which were run, lists the choices made without guidance, and takes the label its release notes go under.
4. The merge into `dev` (%[SWE-082]): by the agent once the checks pass, since nothing blocks `dev`; what needs a decision waits on emanspeaks.
5. The standing pull request from `dev` to `main`, where CI runs on every platform, is reviewed and merged by emanspeaks: that authorizes the release.

A requirement is changed by the pull request that changes its paragraph, and merging it accepts the change; a requirement that is dropped keeps its marker, with the status `removed`.

## Status accounting

The records of each item and change (%[SWE-083]) are git's history and GitHub's: each commit, each pull request with its description and checks, each issue with its milestone and its place in the Roadmap. Each release's notes are generated from the titles and labels of its pull requests (`.github/release.yml`). `skein diff v0.2.1 v0.2.2` lists the requirements added, changed and removed between two releases.

## Audits and reviews

The release's pull request is the review of what it holds ([peer reviews](peer-reviews.md)). Each release also has two configuration audits (%[SWE-084]), after the handbook's reading of SWE-084: a functional one before the release, of what it was to do, and a physical one after it, of what was shipped. They are held by the release review's reviewers, so that no one audits their own changes: emanspeaks audits the agents' changes, an agent audits emanspeaks's (emanspeaks, 2026-12-08). `tools/agent/audit.sh` gathers the evidence of each as a checklist; the auditor checks the rest by reading, and posts both on the release's pull request. Before each release CI also checks that every package the release ships was built, at the version every place states; the files are summed in `SHA256SUMS`, signed and attested.

**The functional configuration audit**, on the pull request from `dev` to `main` before it is merged (`audit.sh fca`):

1. `skein check` on Skein itself finds no problems.
2. Every implemented requirement is satisfied by a design component and cited by a test (`skein coverage --profile implemented`), but for the known exceptions.
3. Every test passed on every platform: the pull request's CI, as the [test report](test-report.md) records.
4. Every issue of the milestone is closed, or moved to the next milestone by emanspeaks: the changes made are the changes approved.
5. Each item changed since the last release (`skein diff`) was changed by a pull request of the release; the deviations and waivers of the [Requirements Mapping Matrix](rmm.md) are current.
6. Every bug of the milestone carries its severity ([problem reports](problem-reports.md)).

**The physical configuration audit**, once CI has released the version (`audit.sh pca VERSION`):

1. The tag is on the commit merged into `main`, which states the version.
2. The CI run that built and released it passed.
3. Every file of the release is in `SHA256SUMS`, with the digest GitHub records for it, and is attested as built by CI.
4. The release has its test report, with every job of the run that tested it ([test report](test-report.md)), and its software bill of materials in SPDX 2.3, naming the program and the extension (%[release.sbom]).
5. No requirement is left TBD or TBR.
6. The [version description](vdd.md) (the release's notes) is written, and the documentation of the release's edition is published.
7. The code is as the design says (items 2 and 3 of the release review's checklist), and the functional audit's findings are resolved.

**Findings** are issues: one found before the release is fixed or moved to the next milestone by emanspeaks; one found after it goes into the next patch release.

**Records:** both checklists, as comments on the release's pull request, and one row a release here.

| Release | Auditors | Functional audit | Physical audit | Findings |
| --- | --- | --- | --- | --- |

## Release management and delivery

A push to `main` of a version that has no tag, when something a release ships has changed, is released by CI (%[SWE-085]): it tags the commit, publishes a GitHub release with Skein for each platform and the VS Code extension's packages, publishes the extension to the Visual Studio Marketplace and Open VSX, closes the version's milestone, and begins the next version on `dev`. The programs are code-signed for Windows (Azure Artifact Signing) and macOS (Developer ID, notarized). Each release's [version description](vdd.md) is its release notes.

## Generated code

Skein has two generators of source code (%[SWE-146]): `tools/agent/register-templates.sh`, which writes the file list of `templates/__root__.zig`, and the coding agents, which write most of the code, tests and documents. The handbook counts AI that writes code as a generator, and the one who submits the code stays responsible for it (topic 7.25). The text of NASA's standards in the templates was taken once by `tools/npr7150` and `tools/pdf`, and is kept by hand from there. Skein uses no models or code generators of a supplier for the program (%[SWE-206]). For each, on the points of SWE-146:

- **Validation of the tool (a):** the script by the test that checks every file of `templates/` is in the list it writes, and nothing else (`src/template/_test/index.zig`); the agents cannot be validated as a program is, so the Claude models are accepted as a family (emanspeaks, 2026-12-11), and their output is held to every check below and measured at each release.
- **Configuration management of the tool and its data (b):** the script is in the repository; for the agents, the model is named in each commit (`Co-Authored-By`), and their standing instructions (`CLAUDE.md`, `.claude/`) are in the repository. Sessions are not recorded: the issue, the instructions and the pull request hold what went in, and the change what came out (emanspeaks, 2026-12-11).
- **Limits and scope (c):** the script writes one file. The agents write any part of Skein, which is not safety-critical; they never approve, record reviews, sign, or merge into `main`, and what no requirement or decision settles goes to emanspeaks.
- **Verification (d):** the same as for any change: the requirements, the tests, the checks of the [test plan](stp.md), the pull request's sections, and the release review and audits.
- **Planned and actual use (e):** each release review records the pull requests the agents made and the findings in them ([peer reviews](peer-reviews.md), measurements).
- **Changes by hand (f):** the file list is changed in the script, never by hand. What the agents write is ordinary source, which anyone may change; nothing writes it again.
- **Inputs, outputs and changes (g):** git holds the script's output and the agents' changes, each with its commit and pull request; the inputs are the issues, the instructions and the template files, all kept.

## Schedule, resources and upkeep of this plan

Configuration management goes on with every change; its tools are git, GitHub and CI. This plan is changed by pull request, as everything else is.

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

Before each release CI checks that every package the release ships was built, at the version every place states (%[SWE-084]); the files are summed in `SHA256SUMS`, signed and attested, so that what was released can be shown to be what was built from the tagged commit. The release's pull request is the review of what it holds. No separate functional or physical configuration audit is held.

## Release management and delivery

A push to `main` of a version that has no tag, when something a release ships has changed, is released by CI (%[SWE-085]): it tags the commit, publishes a GitHub release with Skein for each platform and the VS Code extension's packages, publishes the extension to the Visual Studio Marketplace and Open VSX, closes the version's milestone, and begins the next version on `dev`. The programs are code-signed for Windows (Azure Artifact Signing) and macOS (Developer ID, notarized). Each release's [version description](vdd.md) is its release notes.

## Generated code

The file list of `templates/__root__.zig` is written by `tools/agent/register-templates.sh`; the text of NASA's standards in the templates was taken once by `tools/npr7150` and `tools/pdf`, and is kept by hand from there. What a generator kept in the repository writes is changed in the generator, never by hand (%[SWE-146]). Skein uses no models or code generators of a supplier (%[SWE-206]).

## Schedule, resources and upkeep of this plan

Configuration management goes on with every change; its tools are git, GitHub and CI. This plan is changed by pull request, as everything else is.

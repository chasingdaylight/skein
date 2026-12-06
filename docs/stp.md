+++
document = "SW-STP"
revision = "A"
item = "PRD-06"
maturity = "B"
+++

# Software test plan

How Skein is tested (%[SWE-065]), after handbook topic 5.10. Testing is automated: every check below runs before a change lands on `dev` (`tools/agent/land.sh`) and again in CI for each release, so each release is a full regression run (%[SWE-191]).

## Test levels and types

- **Unit and integration:** `zig build test`. The tests live beside the code, in the `_test/` folders, and most run a command from end to end on a project, or a git repository, written for the test in a temporary directory: so a unit test of a command is also a test of its integration with the graph, the files and git. Each test file names the requirements it checks (`// req:`).
- **The VS Code extension:** its unit tests (`npm run unit`), its types (`npm run typecheck`) and its build, in `editors/vscode/`.
- **System:** Skein on its own project (`skein check`, `skein coverage --profile implemented`); Skein's GitHub Action on a project started from a template, its documents printed to PDF; the example projects and this site rendered by the build of the site.
- **Acceptance:** emanspeaks's review of the release, with its CI run, before he merges it into `main` (%[SWE-034]).

The [test procedures](test-procedures.md) are each of these, as items.

## Test classes and progression

Before a change lands: the checks of `land.sh` on the developer's machine, in the order lint, build, tests, Skein on itself. For a release: the same on every platform in CI, then the packages, then the release, which is published only if every test and lint job passed.

## Environment, sites and schedule

GitHub Actions' hosted runners: Linux (x86-64 and ARM64), Windows, and macOS (ARM64 and x86-64), with the pinned Zig release; and the developer's machine. The tests need no network: what they fetch from a forge is served by fakes. The targeted platforms are the ones the tests run on (%[SWE-073]). Tests run on every change; there is no other schedule.

## Acceptance criteria and coverage

A release is accepted when every test passes on every platform, the linters report nothing, `skein check` reports no problem on Skein's own project, and every implemented requirement is cited by a test, but those verified by inspection ([assurance analyses](sa-analyses.md)). The coverage measured is that of the requirements by tests; the coverage of the code is not measured (%[SWE-189], %[SWE-190]), a departure recorded in the [Requirements Mapping Matrix](rmm.md).

## Witnessing, data and risks

No test is witnessed: Skein has no safety-critical software. The results are the CI runs' logs on GitHub and the checks shown on each pull request. A test that fails is fixed before the change lands; a test that is skipped on a platform says why in its code.

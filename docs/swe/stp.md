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
- **Fuzzing:** the readers of what Skein does not control (documents and item files, TOML, TaskJuggler's language, the importers' formats and test results, the language server's messages, `skein serve`'s requests) have fuzz tests (`fuzz:` in their names, with Zig's own fuzzer): each must end without a panic or a leak on any input. `zig build test` runs each one's corpus; `.github/workflows/fuzz.sh` feeds each 50K inputs of the fuzzer's, on Linux or macOS, as CI's job "Fuzz" does, and keeps the input that fails one. That input becomes part of the test's corpus, and so a test of its own, with the fix (%[principle.any-input]).
- **The VS Code extension:** its unit tests (`npm run unit`), its types (`npm run typecheck`) and its build, in `editors/vscode/`.
- **System:** Skein on its own project (`skein check`, `skein coverage --profile implemented`); Skein's GitHub Action on a project started from a template, its documents printed to PDF; the example projects and this site rendered by the build of the site.
- **Acceptance:** emanspeaks's review of the release, with its CI run, before he merges it into `main` (%[SWE-034]).

The [test procedures](test-procedures.md) are each of these, as items.

## Test classes and progression

Before a change lands: the checks of `land.sh` on the developer's machine, in the order lint, build, tests, Skein on itself. For a release: the same on every platform in CI, then the packages, then the release, which is published only if every test and lint job passed.

## Environment, sites and schedule

GitHub Actions' hosted runners: Linux (x86-64 and ARM64), Windows, and macOS (ARM64 and x86-64), with the pinned Zig release; while GitHub's macOS runners are not handed out, emanspeaks's Mac minis stand in for them as self-hosted runners of the same architectures; and the developer's machine. The tests need no network: what they fetch from a forge is served by fakes. The targeted platforms are the ones the tests run on (%[SWE-073]). Tests run on every change; there is no other schedule.

## Acceptance criteria and coverage

A release is accepted when every test passes on every platform, the linters report nothing, `skein check` reports no problem on Skein's own project, and every implemented requirement is cited by a test, but those verified by inspection ([assurance analyses](sa-analyses.md)). The coverage of the requirements by tests is measured by `skein coverage`, and that of the code by kcov (%[SWE-189], %[SWE-190]): the Coverage job of every CI run validates kcov on a file of known coverage, then runs the tests under it, and reports the lines of `src/` they run in the job's summary, as GitHub's code coverage on the pull request, and in the run's `coverage` artifact, with the files and functions no test compiles (`codestyle --coverage`). The measure is line coverage of the Zig code; the extension's TypeScript is not measured. There is no target yet: one is set once a few releases have given data (#448), a departure recorded in the [Requirements Mapping Matrix](rmm.md). At each release review the code no test reaches is analyzed and classified, and the release's figure is recorded with the review's measurements ([peer reviews](peer-reviews.md)).

Some code is reached only from the program's `main`, so no unit test compiles it, and it is deactivated code for the unit tests (%[SWE-190]): `src/__main__.zig` and `src/cli/usage.zig`, the program's entry and its usage; `fromStdin` of `src/commands/complete.zig`, which reads the words to complete from the process's input; the commands that serve until stopped or until their input ends, `serve` and `say` of `src/commands/serve.zig` and the loops of `src/commands/lsp.zig` and `src/commands/mcp.zig`; and `stdout`, `stderr` and `isAsynchronous` of `src/stdio.zig`, which wrap the process's own streams. The unit tests run what each of them calls: the web server on a port of its own, the language server's and the MCP server's requests. The built program runs them in CI's job "Test" on every platform ([test procedures](test-procedures.md), TST-002): `skein version`, `skein --help`, `skein __complete`, an `initialize` sent to `skein lsp` and to `skein mcp`, and `skein check` on Skein. Functions of compile-time parameters alone run at compile time, and `codestyle --coverage` leaves them out with the functions that return types.

## Witnessing, data and risks

No test is witnessed: Skein has no safety-critical software. The results are the CI runs' logs on GitHub and the checks shown on each pull request. A test that fails is fixed before the change lands; a test that is skipped on a platform says why in its code.

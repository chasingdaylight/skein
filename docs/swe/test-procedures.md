+++
document = "SW-STPR"
revision = "A"
item = "PRD-07"
maturity = "B"
+++

# Software test procedures

The test procedures (%[SWE-065]), after handbook topic 5.14. Each is an item of the type `procedure`. Their steps are scripts, not prose: the jobs of `.github/workflows/ci.yml` and the checks of `tools/agent/land.sh`, run the same way each time, so their results repeat (%[SWE-186]). The requirements each verifies are the ones its tests cite, which [traceability](traceability.md) shows.

## Environment and schedule

As the [test plan](stp.md) says: the developer's machine before a change lands, and CI's runners on every platform for each release.

## Test cases

%procedure[TST-001 regression] **Unit and integration tests.** `zig build test` from the repository's root, after `zig build`. Pass: the command exits with 0 and prints no failure. Run on Linux (x86-64, ARM64), Windows and macOS (ARM64, x86-64) by CI's job "Test", and before each landing.

%procedure[TST-002 system] **Skein on its own project.** `zig-out/bin/skein check`, then `zig-out/bin/skein coverage --profile implemented`, from the repository's root; and the program's entry points that no unit test compiles: `skein version`, `skein --help`, `skein __complete`, and an `initialize` request sent to `skein lsp` and to `skein mcp` on their standard input. Pass: `check` reports no problem, every implemented requirement has a test but those verified by inspection, and each entry point answers. Run by CI's job "Test" on every platform, and before each landing.

%procedure[TST-003 unit] **The VS Code extension.** In `editors/vscode/`: `npm ci`, `npm audit`, `npm run typecheck`, `npm run unit`, `npm run build`. Pass: each exits with 0; `npm audit` finds no known vulnerability. Run by CI's job "Extension", and before a landing that changes the extension.

%procedure[TST-004 regression] **Linters.** `zig fmt --check build build.zig src templates tools site/gen site/build.zig`, markdownlint and cspell at the versions of `.github/workflows/linters.sh`, and `.github/workflows/version.sh`, which checks that every place that states the version agrees. Pass: none reports anything. Run before each landing, and by CI's jobs "Lint" and "Version", all but cspell.

%procedure[TST-005 system] **The GitHub Action.** A project started with `skein init --template npr7123.1d`, its controlled documents printed to PDF by Skein's own action (`action.yml`). Pass: the archive holds at least three PDFs and `documents.tsv` lists `SE-PLAN`. Run by CI's job "Engineering documents".

%procedure[TST-006 system] **The site.** `tools/site.sh`, which renders Skein's documents, the example projects and every earlier release's edition, and builds the site with Zine; and `zig build test` in `site/`. Pass: both exit with 0. Run by `.github/workflows/site.yml`, and before a landing that changes the site.

%procedure[TST-007 acceptance] **The release.** The pull request from `dev` to `main`: its CI run passes every job of TST-001 to TST-005 and builds every package, which the check "CI" that `main` requires sums up; emanspeaks reviews it and merges it. Pass: merged; CI then runs again on `main` and publishes the release.

%procedure[TST-008 unit] **Fuzzing.** `bash .github/workflows/fuzz.sh` from the repository's root, on Linux: 50K inputs of the fuzzer's for each fuzz test. Pass: the script exits with 0, the fuzzer having found no input on which a fuzz test panics, leaks or fails. Run by CI's job "Fuzz"; each fuzz test's corpus also runs in TST-001.

%procedure[TST-009 system] **Performance.** `bash tools/bench/large-project.sh DIR`, then `zig build bench -- SKEIN DIR` with the released Linux program as SKEIN: it times `skein check` and `skein coverage --results results.toml` in the project. Pass: each finishes within the 3 seconds of %[check.performance], and the command exits with 0. Run by CI's job "Compile", on every full run.

+++
document = "SW-CODE"
revision = "A"
item = "PRD-17"
maturity = "B"
+++

# Coding standard

The methods, standards and criteria Skein's code is written to (%[SWE-061]): its secure coding practices (%[SWE-207]), the weakness each rule guards against, and the static analysis that verifies the code against them (%[SWE-135], %[SWE-185]).

**Scope.** The Zig of the program (`src/`), its build (`build/`, `build.zig`), its tools (`tools/`) and the site's generator (`site/gen/`); the TypeScript of the VS Code extension (`editors/vscode/`); the bash scripts and the workflows (`.github/`).

**Where the rules come from.** emanspeaks's code style, the same in each of his projects (files and layout, comments and prose, APIs and errors); the rules of Skein's own `CLAUDE.md`; and what the trial of static analyzers settled with emanspeaks (2026-12-06, #441). `CLAUDE.md` carries these rules for the coding agents, in short; a change to a rule changes both, in the same pull request.

**How they are held.** By the compiler and `zig fmt`, by the analyzers below, and by review: each change by its author's checks, and every change at the release review ([peer reviews](peer-reviews.md)). A rule broken on purpose is broken where it is, with a suppression that names the rule and says why (below); a rule no longer wanted is changed here.

## Files and layout

| Rule | Checked by | Weakness |
| --- | --- | --- |
| A file holds one logical unit (a type, a routine, a table, a concern); a unit too complex for one file gets a folder. Files ideally under 500 lines, never over 1000. Distinct units are never merged to cut the number of files. | codestyle CS006 (over 500, a warning), CS007 (over 1000, an error); review | CWE-1080 |
| Test-only code goes in `_test/` folders. | review | |
| No duplicated code: what one routine uses lives in its file, what several share in one shared file. | review | CWE-1041 |
| Generated code is fixed in its generator, never by hand. Data taken from an outside source says where it came from (file, commit or tag) and that it is regenerated, or, for a standard's text in a template, that it is taken once and kept by hand. | review | |
| Every `@import` is a `const` near the top of the file; the builtin module is `const sysinfo = @import("builtin");`. | ziglint Z028; zwanzig `dupe-import`; codestyle CS002 | |
| No unused imports or declarations. | ziglint Z013; zlint `unused-decls` | CWE-1164 |
| No deprecated declaration of the standard library: its current form. | ziglint Z011; the `zig` skill's table, for what the tools do not know | CWE-477 |
| Formatting is `zig fmt`'s; Zig is indented four spaces, everything else two (`.editorconfig`). | `zig fmt --check` | |
| A switch that maps tags to values has one prong per distinct value (`.a, .b => 1,`). | codestyle CS005 | |

## Errors and memory

| Rule | Checked by | Weakness |
| --- | --- | --- |
| A panic only for an unrecoverable state (a broken invariant, possible memory corruption); bad input is an error the caller can handle. A doc comment says when a function panics. | review | CWE-617, CWE-20 |
| Exact error sets, with plain names (`SliceTooShort`, not `InvalidLda`). | review | CWE-703 |
| Catch only the errors expected. A `catch` that takes a whole error set (`catch {}`, `catch ""`, `catch continue`, `catch return`) says why, in a suppression. | ziglint Z025, Z026; zwanzig `swallowed-error`, `empty-catch-engine`; zlint `no-catch-return`, `suppressed-errors` | CWE-396, CWE-1069 |
| An allocation error is passed on with `try`, never `catch @panic("OOM")`. | codestyle CS001 | CWE-703 |
| The allocator is the first parameter, after a receiver (a `self`, a pointer, or a callback's context). | codestyle CS003 | |
| Slices, not pointers with lengths. | codestyle CS004 | CWE-787, CWE-125 |
| No forced unwrap (`.?`) where the value can be had another way (`orelse`, a capture, a lookup that returns it). Where it cannot, a suppression says why the value is there. A test fails on an unexpected null: `orelse return error.TestUnexpectedNull` (#453). | zwanzig `optional-unwrap` | CWE-476 |
| Memory is held in arenas, per command and per request; the tests run with an allocator that reports leaks and double frees. No pointer to the stack outlives its function, and no index goes past its slice. | the test suite; zwanzig's engines (`stack-escape-engine`, `slice-bounds-engine` and the others) | CWE-401, CWE-416, CWE-562, CWE-125 |
| What a repository or a request supplies is read within bounds: files to 64 MiB, request bodies to 64 KiB (64 MiB for a file's text), every recursive reader to a depth of 256 ([cybersecurity assessment](security.md)). | review; the requirements' tests | CWE-770, CWE-674 |
| No shell: a process takes its arguments as a vector; what reaches git as an address or a refspec comes after `--end-of-options`. | review | CWE-78, CWE-88 |
| Native releases are built `safe`, so an out-of-bounds access, an overflow or a forced unwrap of null stops the program instead of going on. | the release build ([configuration management plan](scmp.md)) | CWE-787, CWE-190 |

## Comments and prose

| Rule | Checked by | Weakness |
| --- | --- | --- |
| Comments are sparse and terse: one short line where possible, a few lines at most. Comments and commented-out lines someone else wrote stay. | review | |
| No em dashes, in code, comments, documents or messages; American English, except names and text that mirror an outside source. | codestyle CS008; cspell | |
| Markdown: one line per paragraph or list item, no hard wraps, no markdownlint warnings. | markdownlint | |

## The extension, the scripts and the workflows

| Rule | Checked by | Weakness |
| --- | --- | --- |
| The extension's TypeScript type-checks strictly and runs programs only through `execFile`, with argument vectors; its dependencies have no advisory left. | `npm run typecheck`; `npm audit`; review | CWE-78, CWE-1395 |
| Scripts are bash. A token is read inside a script, never written on a command line or printed. | review; secret scanning | CWE-214, CWE-532 |
| A workflow takes outside values through `env:`, never `${{ }}` inside `run:`; its triggers are `pull_request`, never `pull_request_target`; every action is pinned to a commit; tokens are read-only except in the release jobs. | review; CodeQL | CWE-94, CWE-829 |

## Suppressions

A suppression names the rules it suppresses and gives its reason, on the line before the code or on the same line:

- zwanzig: `// zwanzig-disable-next-line optional-unwrap -- reason`. No colon after the directive: with one, zwanzig ignores a suppression that has a reason.
- ziglint: `// ziglint-ignore: Z026 reason`.

Where both suppress at one line, ziglint's comes first: zwanzig reads only the line right before the code.

zlint is advisory and takes no suppressions in the code: a finding of its that is not to be fixed is left in its report.

codestyle reports a suppression with no rule or no reason (CS009).

## The analyzers

Each analyzer is pinned (`.github/workflows/analyzers.sh`), and validated in CI before it reads Skein: run on `.github/analyzers/faults.zig`, code with known faults, it must report each rule `.github/analyzers/expected.txt` lists for it ([development plan](sdp.md), tools). A gating analyzer fails CI on a finding, so the `dev` to `main` pull request does not merge with one left; an advisory one's report, in the run's `static-analysis` artifact, is read at each release review, beside the cross-review. `.github/workflows/analyze.sh` runs one, in CI or by hand.

| Analyzer | Pinned | Gating | Rules off, and why |
| --- | --- | --- | --- |
| The Zig compiler and `zig fmt` | 0.17.1 | yes | none |
| codestyle (`tools/codestyle`, `zig build codestyle -- src tools build site/gen`): the rules above that a parse of one file can check and the others leave | with the code | yes | none; CS006 is a warning |
| ziglint | v0.9.0, its sum and attestation checked | yes | Z024, line length: `zig fmt` decides the layout. The style rules Skein does not adopt: Z004 (a type annotation in place of a typed initializer), Z017 (`try` in a `return`), Z020 (`@This()` used inline), Z030 (`self.* = undefined` in `deinit`, of little use where arenas own the memory) and Z035 (an alias in place of `std.X`). Z023, the order of parameters: it wants `comptime` parameters before the allocator, against the standard library's own order (`Allocator.print(a, comptime fmt, args)`); codestyle CS003 checks the allocator's place instead. |
| zwanzig | v0.18.0, built from the commit of its tag for any x86-64 (#630) | yes | `unused-decl`: it counts only the uses in other files it analyzes, so a public declaration used by a module it does not read, or by the build, is reported. `file-as-struct` and `identifier-style`: Skein names a file after its unit, and keeps names that mirror an outside source (the Windows API's constants, a format's keys). `unused-parameter`: the compiler already refuses an unused parameter, and zwanzig misses a use in a `for` range or a type. |
| zlint | a commit of its source, built in CI | no, advisory | `sort-imports` and `no-print`: an order of imports Skein does not adopt, and the printing its tools and tests do on purpose. |
| CodeQL, in GitHub's default setup | GitHub's | its alerts are triaged at the release | none |

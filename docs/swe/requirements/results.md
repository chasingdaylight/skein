# Test results

The user documentation is in `docs/results.md`.

Test results say whether what the items require holds: a CI run's, given to one command, or a record the project keeps, as a project that files test reports must.

%req[results.import]
Skein shall read test results in a format of its own, record which implementation and version produced each, and attach them to the items they are about, and read the results test runners write themselves, JUnit XML and TAP (`results.junit-tap`).

%req[results.formats]
A results file shall be TOML, JSON or YAML, told apart by its extension (`.toml`, `.json`, `.yaml`, `.yml`), each a list of results with the same fields: `test` (its name), `file` (of the test, from the project's root), `item`, `items`, `result` (`pass`, `fail` or `skip`), `implementation`, `version` and `note`, and those `skein result` writes: `by`, `date`, `commit`, `fingerprints` (by item) and `evidence`. In TOML the list is `[[result]]` tables; in JSON an array, or an object with a `result` array; in YAML a list, or a `result:` list. A file that cannot be read, a result without `result`, and a `result` other than the three are reported.

%req[results.junit-tap]
A results file shall also be JUnit XML (`.xml`) or TAP (`.tap`). In JUnit XML each `testcase` is a result: failed with a `failure` or `error` element, skipped with `skipped`, else passed; its file is the `file` attribute of the case or of the nearest `testsuite`; its `item`, `items`, `implementation` and `version` are `property` elements of the case or the nearest suite. In TAP each `ok` or `not ok` line, indented or not, is a result, skipped with a `# SKIP` or `# TODO` directive; a comment `# file: PATH` gives the file of the tests after it, a YAML block after a test its `file`, `item` and `items`, and comments `# implementation:` and `# version:` apply to the whole file; `Bail out!` is a failed result. Files are read with forward slashes and without a leading `./`. For results given with `--results` that name no implementation, `--implementation` and `--implementation-version` say what produced them.

%req[results.kept]
The results files a project keeps shall be read from the files and directories `[results] paths` names, by every command that uses results; `trace` and `coverage` also take `--results FILE`, more than once, for a run's results that are not kept.

%req[results.mapping]
A result shall belong to the items cited in the file of its test (`file`), to the item it names (`item`), a procedure run by a person, say, and to the items that item links to, and to the items it names (`items`). A former ID names the item it was.

%req[results.verdicts]
Per implementation, an item shall pass when every result that belongs to it passed, fail when one failed, and be untested when none belongs to it or all were skipped; results of several implementations are never merged. Of the results a person recorded of one item in one implementation, only the latest counts (by its date, then by its place in the results), so that a later result takes the place of an earlier one; a skip takes no result's place (emanspeaks, 2026-12-05, #358). `coverage` gives, per implementation, how many of the items passed, which failed and which are untested, counting the items of the types a citation set expects to be cited and the items that have results; `trace` gives an item's verdict and its results per implementation.

%req[results.recorded]
`skein result ID pass|fail|skip [--note TEXT] [--by NAME] [--on DATE] [--implementation NAME]` shall record a result a person obtained, such as a procedure of a test plan carried out by hand, in the results the project keeps: in the first of `[results] paths`, a TOML file, or `recorded.toml` in that directory. It records the item, the result, who (default: git's `user.name`), when (default: today), the commit checked out, the note, and the fingerprints of the item and of the items it links to. It refuses an item that does not exist, a project that keeps no results, and a first path that is a file other than TOML.

%req[results.stale]
A result with fingerprints shall be stale once one of the items they are of has changed: it then belongs to no item, and `check` warns that it is to be recorded again.

%req[results.rendered]
A generated coverage page (`render.generated.coverage`) shall also show, when there are results, per implementation how many items passed, failed and are untested, with links to the items that failed. `render` takes `--results` as `coverage` does.

%req[verification.records]
An item whose verification method is not a test (analysis, inspection, demonstration) shall be verified by a record of that verification: a result a person recorded with `skein result`, of the item or of a procedure that links to it, with its evidence, the files that show it (`--evidence PATH`, more than once), kept in git with the project's results. `check` warns about evidence that is not in the project.

%req[verification.coverage]
`skein coverage` shall count, for each verification method the items name, how many of those items are verified as the method requires, and list those that are not: an item verified by `test` by a passing result of a test run, in any implementation, and not by a result a person recorded; any other by the results a person recorded that are not stale, of which the latest of each thing recorded counts (`results.verdicts`), one passing and none failing, so that a later fail undoes an earlier pass. (emanspeaks, 2026-12-05, #358.)

%req[results.unmatched]
A result that belongs to no item shall be listed by `coverage`, and reported by `check` as a warning for the results the project keeps; it is not a problem.

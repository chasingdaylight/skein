+++
document = "SW-METRICS"
revision = "A"
item = "PRD-22"
maturity = "B"
+++

# Software metrics

The measurements of Skein and its work (%[SWE-090], %[SWE-093], %[SWE-094]), after handbook topic 5.05. Each is read from a record the project keeps anyway, so nothing is measured by hand; the measures are used to decide what is next, not reported to a sponsor.

## Progress

- **Work:** the issues of each milestone, open and closed, and their status in the Roadmap; the releases made.
- **The plan:** the forecast of the cost and the schedule to v1.0.0 against the actuals, at each release ([cost and schedule](estimates.md)).
- **Tests:** the tests run and passed in each CI run, on each platform.
- **Performance:** the time of `skein check` and `skein coverage` on a large project, in each full CI run's job "Compile", against the limit of %[check.performance].

## Functionality and quality

- **Requirements:** the requirements implemented, planned and removed in each release (`skein diff` between its tag and the one before), and those verified by test (below).
- **Problems:** the issues labeled `bug`, open and closed, by release ([problem reports](problem-reports.md)).
- **Reviews:** the pull requests of each release, and the changes asked for in its review.

## Requirements volatility

The requirements added, changed and removed between two releases, from `skein diff vX.Y.Z vX.Y.W` (%[SWE-200]). No requirement is ever to be decided: a question is an issue for emanspeaks, and the requirement is written once it is answered.

```skein
coverage profile=implemented
```

## Analysis

At each release, an agent compares each measure with the last release's and files an issue for a change that calls for action: fewer tests passing, more open bugs, requirements implemented with no test, or the forecast's moving by more than a month, which goes to emanspeaks as [cost and schedule](estimates.md) says (%[SWE-093]). The issue is in the Roadmap like any other work.

## Characteristics

Zig for the program, its build and its tools; TypeScript for the VS Code extension; Markdown and TOML for the documents, the templates and the project. The size is the repository's; all of it is new code, but the copied `vendor/` code, and the standards' text taken once from NASA's pages.

+++
document = "SW-STR"
revision = "A"
item = "PRD-08"
maturity = "B"
+++

# Software test report

The results of testing (%[SWE-065], %[SWE-068]), after handbook topic 5.11: one for each release, as its CI run.

## Overview

A release of Skein exists only if its tests passed: CI publishes it only when every job of the [test procedures](test-procedures.md) has passed on every platform. The results of each run are on GitHub, in the run's logs and in the checks of its pull request; a release's notes link the pull requests it holds, and each of those its checks. The test environment is the one the software runs in, so it limits nothing.

## Results

The requirements verified, from the tests that cite them:

```skein
coverage profile=implemented
```

## Problems and deviations

A test that fails is mended before the change lands or the release is made; what cannot be mended at once becomes an issue ([problem reports](problem-reports.md)). The requirements verified by inspection instead of by test are in the [assurance analyses](sa-analyses.md).

## Test log

Each run's date, commit, platform and the versions of its tools are in its log on GitHub Actions, for the run of the pull request from `dev` to `main` and for the push to `main` that releases. GitHub keeps the logs for a limited time, so each release keeps its own record (emanspeaks, 2026-12-11): `skein-vVERSION-test-report.md`, a file of the release, summed in `SHA256SUMS` and attested with the rest, gives the commit and the run, and for each platform its runner image, its Zig, its unit tests' count and `skein check` on Skein, with the extension's unit tests and the mermaid check. CI writes it only when every job passed; the physical configuration audit checks that it is there ([configuration management plan](scmp.md)).

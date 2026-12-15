+++
document = "SA-RMM"
revision = "A"
item = "PRD-29"
maturity = "B"
+++

# Software assurance requirements mapping matrix

How the tasks of NASA-STD-8739.8B are carried out for each requirement of NPR 7150.2D that binds Skein (%[SASS-01]), built from Skein's own [Requirements Mapping Matrix](rmm.md): tasks under a requirement that does not apply drop out with it. Skein has no software assurance organization apart from its development; the deviation TLR-001 in the Requirements Mapping Matrix asks that the project do the assurance itself, by the checks and the cross-review of its [assurance plan](sap.md): no change is reviewed only by its author. Until that deviation is approved, every task the project performs is recorded here as partially compliant: done, but not independently.

A row is an item of the type `assurance`, linked by `performs` to the task groups it covers (a group's tasks are its parts in the standard), of the category FC, T, PC, NC or NA, with where its evidence is, its rationale and its risk. All rows are for the one component, `skein`: the program, its extension and its documents.

## The matrix

```skein
matrix performs profile=assured from.columns=category,component,evidence
```

## Planning and management

%assurance[sa.plans PC component=skein performs=SA-013,SA-022,SA-033,SA-034,SA-036,SA-037,SA-139,SA-121,SA-125 evidence="SAP; SDP; RMM; skein check" rationale="Performed by the project, not by an independent assurance organization, with the plans reviewed across authors at each release (TLR-001)." risk="Low: the plans are reviewed by someone other than their author, but within the project."] The plans are in place and kept with the code ([development](sdp.md), [configuration management](scmp.md), [assurance](sap.md), [maintenance](maintenance-plan.md)); the assurance plan is the project's; the Requirements Mapping Matrix is checked by `skein check` and counted by `skein coverage`, which says which requirement has no row.

%assurance[sa.tracking PC component=skein performs=SA-024,SA-016,SA-018,SA-017,SA-176 evidence="Roadmap; milestones; milestone reviews; records" rationale="Performed by the project (TLR-001); the schedule's dates are a forecast (TLR-002)." risk="Low: progress is visible to anyone in the Roadmap and the milestones."] Progress is confirmed against the Roadmap and the milestones, the reviews at each release ([milestone reviews](reviews.md)), the training in `CLAUDE.md` and the skills, and the records in git and on the forge.

%assurance[sa.estimates PC component=skein performs=SA-015,SA-151 evidence="Estimates; TLR-002" rationale="Performed by the project (TLR-001): the estimate is assessed when emanspeaks approves the plan; it holds no assurance cost apart (TLR-002)." risk="Low: no budget is committed."] The estimate is assessed with the plan, at each release ([cost and schedule](estimates.md)).

%assurance[sa.classification PC component=skein performs=SA-020,SA-205 evidence="Classification; safety-criticality determination" rationale="The classification and the determination are the project's own, without a concurring SMA organization (TLR-001)." risk="Low: Skein flies nothing and controls no hardware; a project that relies on it classifies its own use of it."] The [classification](classification.md) and the [safety-criticality determination](safety-criticality.md) are recorded with their reasons.

%assurance[sa.reused PC component=skein performs=SA-027,SA-146,SA-211 evidence="SDP, components; peer reviews" rationale="Performed by the project (TLR-001); the components are tested to the level of Skein's own code, and their defects watched at each release." risk="Low: the components are few, pinned, and checked at each release."] Off-the-shelf and open source software is recorded with its origin and license, tested and watched ([development plan](sdp.md), components); code written by coding agents is reviewed and tested as anyone's is.

## Security

%assurance[sa.security PC component=skein performs=SA-154,SA-156,SA-159,SA-207 evidence="Cybersecurity assessment; risks; CI" rationale="Performed by the project (TLR-001), against NIST SP 800-218 and the CWE Top 25." risk="Medium: no independent security review; a release is summed, signed and attested, and fetches and runs nothing it was not built with."] The [cybersecurity assessment](security.md) analyzes the weaknesses of each attack surface, the security risks are in the [risks](risks.md), their mitigations tested where they are behaviors, and the coding rules of `CLAUDE.md` followed and reviewed.

%assurance[sa.secure-coding PC component=skein performs=SA-185,SA-210 evidence="Coding standard; CI; risks" rationale="The coding standard's secure practices are verified by its analyzers in CI, but no detection of adversarial actions is built (#408)." risk="Low for a tool that runs on the user's own files; the risk of `skein serve` for a team is in the risks."] The [coding standard](coding-standard.md) is assessed at each release review, with the analyzers' reports; there is no detection of adversarial actions to assess.

## Requirements, design and code

%assurance[sa.requirements PC component=skein performs=SA-050,SA-051,SA-184,SA-053,SA-054,SA-055,SA-052 evidence="Requirements; traceability; skein check; skein coverage" rationale="Performed by the project (TLR-001); traceability is checked by the tool itself." risk="Low: every requirement is checked for its links and citations on every change."] The requirements are analyzed and traced by Skein on itself: `skein check` refuses a broken link, `skein coverage` lists what has no design or test ([traceability](traceability.md)), and a change to a requirement goes in the pull request that changes the behavior.

%assurance[sa.design PC component=skein performs=SA-057,SA-058,SA-060,SA-061 evidence="Design; code citations; CLAUDE.md" rationale="Performed by the project (TLR-001)." risk="Low: the design is cited from the code, and the coding rules are checked by zig fmt and the reviews."] The [design](design.md) is reviewed with each change to it, each component is cited from the code that implements it (`// implements:`), and the code is held to the coding rules of `CLAUDE.md`.

%assurance[sa.analysis PC component=skein performs=SA-135,SA-136,SA-189,SA-190 evidence="CI, the analyzers and the Coverage job; TLR-004; SDP, tools" rationale="The static analysis and coverage results are in each CI run and assessed by the project (TLR-001); the coverage has no target yet (TLR-004)." risk="Low: the code no test reaches is classified at each release."] The static analysis and code coverage results are assessed at each release review, from the run's `static-analysis` and `coverage` artifacts; the tools' validation and acceptance are confirmed from the [development plan](sdp.md).

## Tests

%assurance[sa.tests PC component=skein performs=SA-062,SA-186,SA-065,SA-066,SA-187,SA-068,SA-071,SA-073,SA-191 evidence="STP; test procedures; test report; CI" rationale="Performed by the project (TLR-001); the results are read, and kept with each release in its test report." risk="Low: every test runs on five platforms in CI and before every landing."] The tests are confirmed by CI and by `skein check`, which counts the requirements each test cites ([test plan](stp.md), [procedures](test-procedures.md), [report](test-report.md)).

## Release, operations and maintenance

%assurance[sa.release PC component=skein performs=SA-063,SA-075,SA-077,SA-194,SA-195,SA-196 evidence="VDD; maintenance plan; release workflow" rationale="Performed by the project (TLR-001)." risk="Low: a release is built, summed, signed and attested by CI from a reviewed commit."] Each release is confirmed by its [version description](vdd.md), its attested files and emanspeaks's review of the release pull request; maintenance and retirement are in the [maintenance plan](maintenance-plan.md).

%assurance[sa.cm PC component=skein performs=SA-079,SA-080,SA-081,SA-082,SA-083,SA-084,SA-085 evidence="SCMP; git; forge; the audit records" rationale="Performed by the project; the configuration audits of each release are held by the release review's reviewers, none auditing their own changes, and their records confirmed in that review; there is no separate assurance organization (TLR-001)." risk="Low: git and the forge record every change and who made it."] Configuration management is confirmed by the [configuration management plan](scmp.md), its audit records, git's history and the protected branches.

## Risks, reviews, measurements and problems

%assurance[sa.risks PC component=skein performs=SA-086 evidence="Risks" rationale="Performed by the project (TLR-001)." risk="Low: the risks are few and reviewed at each release."] The [risks](risks.md) are reviewed at each release.

%assurance[sa.peer-reviews PC component=skein performs=SA-087,SA-088,SA-089 evidence="Peer reviews; TLR-005" rationale="Peer review is the release review, to a checklist and with its measurements, and the checks of each pull request; not an inspection of each change (TLR-001, TLR-005)." risk="Low: a change is reviewed as part of its release, not by itself."] The [peer reviews](peer-reviews.md) are confirmed by the release pull requests, their reviews and their measurements.

%assurance[sa.measurements PC component=skein performs=SA-090,SA-093,SA-094,SA-199 evidence="Metrics" rationale="Performed by the project (TLR-001), by the documented procedures of the metrics and the estimates." risk="Low: the measurements are produced by skein coverage and the forge on every release."] The [metrics](metrics.md) are reviewed at each release.

%assurance[sa.problems PC component=skein performs=SA-201,SA-202,SA-203 evidence="Problem reports" rationale="Performed by the project (TLR-001); the records are the forge's issues, each with its severity." risk="Low: every problem is an issue labeled bug, fixed by a test that shows it."] The [problem reports](problem-reports.md) are confirmed by the issues labeled `bug`, each closed by the pull request that fixes it.

## Not applicable

%assurance[sa.na NA component=skein performs=SA-039,SA-040,SA-042,SA-046,SA-045,SA-070,SA-143,SA-157,SA-174,SA-192,SA-206,SA-147,SA-148 evidence="RMM" rationale="The requirements these tasks assure do not apply to Skein: it has no supplier, no safety-critical software, no hazardous requirements, no software architecture review board, no access control of its own, no planning parameters of a program and no Agency catalog entry (RMM)." risk="None beyond those recorded in the RMM."] These tasks drop out with the requirements they assure, as the [Requirements Mapping Matrix](rmm.md) records.

## IV&V

IV&V is not performed on Skein (the template's option `ivv` is not set): there are no rows of section 4.4.2.

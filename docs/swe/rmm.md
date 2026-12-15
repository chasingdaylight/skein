+++
document = "SW-RMM"
revision = "A"
item = "PRD-02"
maturity = "B"
+++

# Requirements Mapping Matrix

How Skein meets each requirement of NPR 7150.2D that binds a class C project that is not safety-critical (%[SWE-125], %[SWE-139]), with the tailoring asked for it (%[SWE-121]); after the handbook's PAT-057 checklist. Each row is an item of the type `compliance`, linked by `complies` to the requirement: FC (fully compliant), T (tailored), PC (partially compliant), NC (not compliant) or NA (not applicable), with where the evidence is; a PC, NC or NA row gives its rationale and risk. A row that departs from the requirement because Skein is the project of one maintainer and coding agents names the deviation asked for it, below.

## The matrix

```skein
matrix complies profile=class columns=section,title from.columns=category,evidence
```

## Chapter 3: management

%compliance[rmm.swe-033 FC complies=SWE-033 evidence="Design, section 1"] The design weighs the free tools (Doorstop, sphinx-needs and others) against building Skein, and says why it is built ([design](design.md), section 1).

%compliance[rmm.swe-013 FC complies=SWE-013 evidence="SDP, SCMP, SAP, maintenance plan, risks"] The plans cover the whole life cycle: [development](sdp.md), [configuration management](scmp.md), [assurance](sap.md) and [maintenance](maintenance-plan.md); the security plan is the development plan's "Quality, safety, security and privacy" with the security [risks](risks.md).

%compliance[rmm.swe-024 FC complies=SWE-024 evidence="SDP, work breakdown; estimates, the forecast against the actual; docs/swe/plan.tjp"] The actuals are compared with the plan's forecast at each release, by the procedure of [cost and schedule](estimates.md), and tracked between releases in the Roadmap's status of each issue and in each milestone's issues done ([development plan](sdp.md)).

%compliance[rmm.swe-034 FC complies=SWE-034 evidence="STP, acceptance criteria; TST-007"] The acceptance criteria of a release are the [test plan](stp.md)'s, and its acceptance is TST-007, emanspeaks's review and merge.

%compliance[rmm.swe-036 FC complies=SWE-036 evidence="SDP; software documents; VDD; CLAUDE.md"] The processes are the [development plan](sdp.md) and the repository's `CLAUDE.md`; the documents are listed in [Skein's software documents](software.md); the deliverables in the [version description](vdd.md); the tasks are the issues.

%compliance[rmm.swe-037 FC complies=SWE-037 evidence="SDP, life cycle; milestone reviews"] The milestones are the releases, each a GitHub milestone, reviewed by the pull request that releases it ([milestone reviews](reviews.md)).

%compliance[rmm.swe-039 NA complies=SWE-039 evidence="SDP, suppliers" rationale="Skein has no software developers under contract: the maintainer and the coding agents, which are tools of the project, write it in the open." risk="None."] No supplier reports to the project.

%compliance[rmm.swe-040 NA complies=SWE-040 evidence="SDP, suppliers" rationale="No supplier; every product, trace, change and non-conformance is in the public repository." risk="None."] No supplier provides products.

%compliance[rmm.swe-042 NA complies=SWE-042 evidence="SDP, suppliers" rationale="No supplier; the source code is public, in a modifiable format, under the MIT license." risk="None."] No supplier provides source code.

%compliance[rmm.swe-139 FC complies=SWE-139 evidence="This matrix"] Every requirement the class invokes has its row here.

%compliance[rmm.swe-121 FC complies=SWE-121 evidence="This matrix, tailoring; the plans"] Each deviation is recorded below, and the plan it bears on says what is done in its place.

%compliance[rmm.swe-125 FC complies=SWE-125 evidence="This matrix; SA-RMM"] This matrix, kept in git with the project, with the [assurance mapping matrix](sa-rmm.md) built from it.

%compliance[rmm.swe-027 FC complies=SWE-027 evidence="SDP, components; vendor/README.md" rationale="The components that ship in the program or the extension (Zig's standard library, mermaid.js, vscode-languageclient and what it brings) are pinned, recorded with their origin and license, tested to the level of Skein's own code for the same use, and their defects watched at each release (tools/agent/components.sh)."] The off-the-shelf and open source components ([development plan](sdp.md), components).

%compliance[rmm.swe-015 FC complies=SWE-015 evidence="Estimates; docs/swe/plan.tjp"] One cost estimate model, as a class C project needs: Skein's own plan, bottom up from the effort of its tasks, the hours of its people and the prices of its services, with its parameters ([cost and schedule](estimates.md)).

%compliance[rmm.swe-151 PC complies=SWE-151 evidence="Estimates" rationale="The estimate covers the work to v1.0.0, not the maintenance after it, and holds the cost of assurance within the project's effort, not apart (TLR-002)." risk="Low: no budget or date is committed against it."] The estimate is based on the work left, its size and the services used (b, c, f), with its uncertainty and risks (d); it covers the life cycle to v1.0.0 (a) and assurance within the project's effort (e) ([cost and schedule](estimates.md)).

%compliance[rmm.swe-174 NA complies=SWE-174 evidence="Estimates" rationale="Skein belongs to no NASA Center, and has no Center measurement repository to submit to." risk="None."] No planning parameters are submitted.

%compliance[rmm.swe-016 FC complies=SWE-016 evidence="Estimates, schedule; docs/swe/plan.tjp; the Roadmap"] The software schedule is the plan's forecast, with its critical dependencies and path, kept at each release; Skein has no system schedule, hardware or other project to coordinate with ([cost and schedule](estimates.md)).

%compliance[rmm.swe-018 FC complies=SWE-018 evidence="Estimates, schedule; the release pull request"] The work's status is reviewed with emanspeaks in its issues and pull requests, and as a whole at each release; issues are tracked to their closing.

%compliance[rmm.swe-046 NA complies=SWE-046 evidence="SDP, suppliers" rationale="No supplier." risk="None."] No supplier schedule.

%compliance[rmm.swe-017 FC complies=SWE-017 evidence="SDP, training"] The training is the documentation for users, and `CLAUDE.md` and the skills for the coding agents, which read them before each task ([development plan](sdp.md)).

%compliance[rmm.swe-020 FC complies=SWE-020 evidence="Classification"] Class C, with its reasons ([classification](classification.md)).

%compliance[rmm.swe-176 FC complies=SWE-176 evidence="Classification; this matrix; git"] The classification, this matrix and the determination are kept in git for the life of the project; there is no independent classification assessment to keep (TLR-001).

%compliance[rmm.swe-022 NC complies=SWE-022 evidence="SAP; SA-RMM" rationale="A project of one maintainer has no software assurance organization independent of its development (TLR-001); assurance is built into the checks of every change and the cross-review of each release, in which emanspeaks reviews the agents' changes and an agent his." risk="Low: the reviewer is never the author, but is within the project."] Assurance is planned and done by the project itself ([assurance plan](sap.md)); no IV&V is required ([IV&V plan](ivv-plan.md)).

%compliance[rmm.swe-205 FC complies=SWE-205 evidence="Safety-critical software determination"] Not safety-critical, determined against NASA-STD-8739.8B's criteria by emanspeaks, who holds the role of the SMA organization ([determination](safety-criticality.md)).

%compliance[rmm.swe-146 FC complies=SWE-146 evidence="SCMP, generated code; peer reviews, measurements" rationale="The two generators, the template list's script and the coding agents (AI that writes code is a generator, handbook topic 7.25), each on the seven points: validated or accepted, under configuration management, limited in scope, their output verified as any code, their use measured at each release, changed by hand by rule, their inputs and outputs kept."] Generated code, the coding agents' included.

%compliance[rmm.swe-206 NA complies=SWE-206 evidence="SCMP, generated code" rationale="No supplier generates code for Skein from models or simulations." risk="None."] No supplier's inputs to code generation.

%compliance[rmm.swe-147 NA complies=SWE-147 evidence="LICENSE" rationale="Skein is not developed for the U.S. Government; it is open source under the MIT license, which allows any reuse." risk="None."] No reuse requirements for U.S. Government purposes.

%compliance[rmm.swe-148 NA complies=SWE-148 evidence="LICENSE" rationale="Skein is not NASA software; it is public, and anyone may use it." risk="None."] Not contributed to NASA's software catalog.

%compliance[rmm.swe-156 FC complies=SWE-156 evidence="Cybersecurity assessment; SECURITY.md" rationale="Skein is assessed against NIST SP 800-218 (the SSDF), which stands in for the Agency's policies that do not reach it, with its components, at each release; each finding is an issue."] The [cybersecurity assessment](security.md).

%compliance[rmm.swe-154 FC complies=SWE-154 evidence="Risks"] The cybersecurity risks and their mitigations are in the [risks](risks.md).

%compliance[rmm.swe-157 NA complies=SWE-157 evidence="Risks; serve.sign-in" rationale="NASA-STD-1006 is for space systems; Skein is none. Its one way to be reached over a network, skein serve, refuses any address but the computer's own without sign-in (serve.sign-in)." risk="Low."] No space system protection applies.

%compliance[rmm.swe-159 PC complies=SWE-159 evidence="Cybersecurity assessment, weaknesses; the tests of the requirements it cites" rationale="The weaknesses of the CWE Top 25 are analyzed for each attack surface; each mitigation in place has its requirement and tests; the mitigations of the first assessment's findings (#496 to #505) are not yet in place, and each comes with its test." risk="Medium until #496 to #505 are fixed: the worst lets a repository's configuration run a command."] The security mitigations are tested where they are in place; the rest are issues.

%compliance[rmm.swe-207 FC complies=SWE-207 evidence="Coding standard; cybersecurity assessment"] The secure coding practices are the rules of the [coding standard](coding-standard.md), each with the weakness it guards against.

%compliance[rmm.swe-185 FC complies=SWE-185 evidence="Coding standard, the analyzers; CI"] The code is checked against the [coding standard](coding-standard.md) by its analyzers in CI, and the `dev` to `main` pull request does not merge with a finding left.

%compliance[rmm.swe-210 NC complies=SWE-210 evidence="#408" rationale="No requirement yet collects, reports or keeps data of adversarial actions; logging failed sign-ins to skein serve is #408." risk="Low: skein serve is run by a team behind its own sign-in."] Not yet met.

## Chapter 3: requirements and traceability

%compliance[rmm.swe-052 FC complies=SWE-052 evidence="Traceability" rationale="Requirements are traced to design, design to code and requirements to tests, each counted; there are no higher-level requirements or hazards; non-conformances are issues that name the requirements they are against, which Skein reads and traces (#507)."] The traces are on the [traceability](traceability.md) page.

%compliance[rmm.swe-050 FC complies=SWE-050 evidence="SRS; docs/swe/requirements/"] The requirements are established, recorded and approved by merge ([requirements](srs.md)).

%compliance[rmm.swe-051 FC complies=SWE-051 evidence="SRS; design"] The requirements are derived from the [design](design.md) and emanspeaks's decisions; there are no system, safety or hardware requirements to flow down ([requirements](srs.md)).

%compliance[rmm.swe-184 FC complies=SWE-184 evidence="SRS, design and implementation constraints"] The requirements say that Skein has no hardware, operator or safety constraints, and give its design constraints.

%compliance[rmm.swe-053 FC complies=SWE-053 evidence="SCMP, change control"] A requirement changes only by the pull request that changes the behavior.

%compliance[rmm.swe-054 FC complies=SWE-054 evidence="SRS, rationale; skein check"] Where the code and a requirement disagree, the requirement wins and the code or the wording is fixed; `skein check` reports what does not hold together, and issues track the rest.

%compliance[rmm.swe-055 FC complies=SWE-055 evidence="SDP, verification and validation"] Skein is validated by its use on its own project, on Cesium's specification and on the examples, and by what its users report.

## Chapter 4: engineering

%compliance[rmm.swe-057 FC complies=SWE-057 evidence="Design"] The architecture is the [design](design.md), sections 2 to 10, and its components, section 15.

%compliance[rmm.swe-143 NA complies=SWE-143 evidence="Classification" rationale="Skein is not a category 1 or 2 project of NPR 7120.5." risk="None."] No architecture review is required.

%compliance[rmm.swe-058 FC complies=SWE-058 evidence="Design, section 15; each file's doc comment"] Each component names its files, and each file's doc comment describes its unit.

%compliance[rmm.swe-060 FC complies=SWE-060 evidence="src/, editors/vscode/"] The design is implemented in the code, which cites its components.

%compliance[rmm.swe-061 FC complies=SWE-061 evidence="Coding standard; zig fmt"] The [coding standard](coding-standard.md): the rules of Skein's Zig, TypeScript, scripts and workflows, each with the check that holds it; `CLAUDE.md` carries them in short for the coding agents.

%compliance[rmm.swe-135 FC complies=SWE-135 evidence="Coding standard, the analyzers; STP, coverage; CI; SAP"] Static analysis is the compilers' and the analyzers of the [coding standard](coding-standard.md), and code coverage kcov's ([test plan](stp.md)), in CI.

%compliance[rmm.swe-062 FC complies=SWE-062 evidence="STP; TST-001"] The code is unit tested by `zig build test` and the extension's tests.

%compliance[rmm.swe-186 FC complies=SWE-186 evidence="Test procedures"] The tests run on projects written for them, with fakes for the network, so their results repeat.

%compliance[rmm.swe-063 FC complies=SWE-063 evidence="VDD"] Each release's version description is its GitHub release ([version description](vdd.md)).

%compliance[rmm.swe-136 FC complies=SWE-136 evidence="SDP, engineering environment, tools" rationale="Each tool that builds or checks what Skein ships is pinned and validated on every change and on each new version; the others are validated by use; emanspeaks accepts each for its use."] The tools are validated and accepted.

%compliance[rmm.swe-065 FC complies=SWE-065 evidence="STP; test procedures; the tests; test report"] The [test plan](stp.md), [procedures](test-procedures.md), tests and [report](test-report.md).

%compliance[rmm.swe-066 FC complies=SWE-066 evidence="Test procedures; traceability"] Every implemented requirement is tested, but two verified by inspection.

%compliance[rmm.swe-187 FC complies=SWE-187 evidence="Test procedures"] The tests run on committed code: in CI, on the commit tested; before landing, on the change to be committed.

%compliance[rmm.swe-068 FC complies=SWE-068 evidence="Test report; the release's test report" rationale="Each run's results are evaluated by its pass or fail; the results of the run that tested a release (each platform, the extension, the diagrams) are written into its test report, a file of the release, summed and attested, kept as long as the release is."] The results are evaluated per run and kept with each release ([test report](test-report.md)).

%compliance[rmm.swe-070 NA complies=SWE-070 evidence="Classification" rationale="Skein qualifies no flight software or equipment." risk="None."] No models or simulations qualify flight software.

%compliance[rmm.swe-071 FC complies=SWE-071 evidence="SCMP, change control"] The tests change with the requirements, in the same pull request.

%compliance[rmm.swe-073 FC complies=SWE-073 evidence="STP, environment"] The tests run on every platform Skein is released for.

%compliance[rmm.swe-189 PC complies=SWE-189 evidence="STP, acceptance criteria and coverage; CI, the Coverage job; peer reviews, measurements" rationale="The line coverage of the Zig code is measured and reported on every CI run and recorded at each release, with no target yet (TLR-004)." risk="Low: every behavior has a requirement and a test, and the code no test reaches is classified at each release."] Line coverage of the Zig code by kcov, selected and reported as the [test plan](stp.md) says, recorded at each release review ([peer reviews](peer-reviews.md)).

%compliance[rmm.swe-190 PC complies=SWE-190 evidence="STP; peer reviews, checklist" rationale="As for SWE-189: the results are analyzed with no target to verify against (TLR-004)." risk="Low."] At each release review the code no test reaches is analyzed and classified, an issue filed for each ([peer reviews](peer-reviews.md)).

%compliance[rmm.swe-191 FC complies=SWE-191 evidence="STP; TST-001"] Every change and every release runs every test.

%compliance[rmm.swe-192 NA complies=SWE-192 evidence="Hazards" rationale="No requirement traces to a hazard: Skein has none." risk="None."] No hazardous requirements.

%compliance[rmm.swe-211 FC complies=SWE-211 evidence="SDP, components; CI: the test suite, the mermaid check, the extension's tests" rationale="Each component is tested to the level of the code Skein develops for the same use: Zig's standard library by the test suite on five platforms, mermaid.js by drawing every kind of diagram Skein writes (tools/mermaid/check.sh), vscode-languageclient by the extension's and the server's tests."] The components are tested as Skein's own code is.

%compliance[rmm.swe-075 FC complies=SWE-075 evidence="Maintenance plan"] Maintenance and retirement are planned ([maintenance plan](maintenance-plan.md)); Skein has no operations of its own.

%compliance[rmm.swe-077 FC complies=SWE-077 evidence="VDD; SCMP, release management"] Each release is delivered with its notes, and the repository at its tag is its record.

%compliance[rmm.swe-194 FC complies=SWE-194 evidence="SCMP, release management; TST-007"] A release is made only when its milestone's issues are done, every test passes and emanspeaks merges it.

%compliance[rmm.swe-195 FC complies=SWE-195 evidence="Maintenance plan"] Maintenance is development by the same process.

%compliance[rmm.swe-196 FC complies=SWE-196 evidence="Maintenance plan, retirement"] The repository is the archive.

## Chapter 5: supporting processes

%compliance[rmm.swe-079 FC complies=SWE-079 evidence="SCMP"] The [configuration management plan](scmp.md).

%compliance[rmm.swe-080 FC complies=SWE-080 evidence="SCMP, change control"] Every change is an issue and a pull request.

%compliance[rmm.swe-081 FC complies=SWE-081 evidence="SCMP, identification"] The configuration items and their versions.

%compliance[rmm.swe-082 FC complies=SWE-082 evidence="SCMP, change control"] The levels (`dev`, `main`), who makes changes (the agents) and who authorizes them (emanspeaks).

%compliance[rmm.swe-083 FC complies=SWE-083 evidence="SCMP, status accounting"] Git's and GitHub's records, and each release's notes.

%compliance[rmm.swe-084 FC complies=SWE-084 evidence="SCMP, audits and reviews; the audit records" rationale="Each release has a functional configuration audit before it and a physical one after it, to checklists, by the release review's reviewers, none auditing their own changes; their records are on the release's pull request and in the SCMP."] Each release's configuration audits.

%compliance[rmm.swe-085 FC complies=SWE-085 evidence="SCMP, release management"] CI builds, signs, publishes and archives each release.

%compliance[rmm.swe-045 NA complies=SWE-045 evidence="SDP, suppliers" rationale="No joint NASA and developer audits: no supplier." risk="None."] No joint audits.

%compliance[rmm.swe-086 FC complies=SWE-086 evidence="Risks"] The [risks](risks.md), reviewed with each release.

%compliance[rmm.swe-087 PC complies=SWE-087 evidence="Peer reviews" rationale="Each change lands on dev after its checks; the review by another person is the release's, of all its changes, to a checklist (TLR-005)." risk="Low: a change is reviewed by a second person only with the rest of its release, but every change is, to a checklist."] Peer review is the release's ([peer reviews](peer-reviews.md)).

%compliance[rmm.swe-088 FC complies=SWE-088 evidence="Peer reviews, checklists and criteria" rationale="The release review has its participants, entry and exit criteria and a checklist; its findings are issues."] Reviews have their checklist and criteria.

%compliance[rmm.swe-089 FC complies=SWE-089 evidence="Peer reviews, measurements" rationale="Each release review records its reviewers, pull requests, time and findings."] Review measurements, one row a release.

%compliance[rmm.swe-090 FC complies=SWE-090 evidence="Metrics"] The [metrics](metrics.md), read from the records the project keeps.

%compliance[rmm.swe-093 FC complies=SWE-093 evidence="Metrics, analysis; estimates, the forecast against the actual"] The measurements are analyzed at each release by the documented procedures of the [metrics](metrics.md) and of [cost and schedule](estimates.md).

%compliance[rmm.swe-094 FC complies=SWE-094 evidence="The public repository"] Every measurement and the status of the work are public, on GitHub.

%compliance[rmm.swe-199 PC complies=SWE-199 evidence="Metrics; tools/bench/large-project.sh" rationale="Functionality is measured by the coverage of the requirements; performance by tools/bench/large-project.sh, run when a change bears on it, with no requirement setting a time (TLR-002)." risk="Low."] Functionality is measured on every change, performance when it matters.

%compliance[rmm.swe-201 FC complies=SWE-201 evidence="Problem reports"] Non-conformances are GitHub issues, tracked to their closing ([problem reports](problem-reports.md)).

%compliance[rmm.swe-202 FC complies=SWE-202 evidence="Problem reports, severity; the labels severity: 3 and severity: 4" rationale="The levels are defined, and each bug carries its level as a label, checked by the functional audit of each release."] Each problem's severity is recorded ([problem reports](problem-reports.md)).

%compliance[rmm.swe-203 FC complies=SWE-203 evidence="SDP, components; problem reports; tools/agent/components.sh" rationale="At each release review, the advisories that name the versions pinned and the newer releases' notes are read (tools/agent/components.sh); a defect that reaches Skein becomes an issue labeled upstream, with its workaround."] The components' defects are assessed at each release.

## Tailoring

Deviations, each an item of the type `tailoring` linked by `tailors` to the requirements it relieves, in force once approved by the Engineering and the SMA Technical Authorities (NPR 7150.2D, 2.1.8.2; %[SWE-126]): for Skein, emanspeaks in both roles. They are deviations, not waivers: each is asked as Skein is first held to the NPR, for the life of the project.

%tailoring[TLR-001 deviation approved tailors=SWE-022 risk="Low: the reviewer of a change is never its author, but is within the project, and sees it only at its release (TLR-005)." mitigation="Cross-review at each release: emanspeaks reviews the changes the coding agents made, and an agent reviews the changes emanspeaks made, filing each finding as an issue; GitHub Copilot, outside both authors, reviews the pull requests emanspeaks asks it to; the checks are automated and run on every change; a project that relies on Skein accredits it as a tool."] **Assurance by the project, by cross-review.** A project of one maintainer has no software assurance organization independent of its development, and an open source project without a budget cannot engage one or pay for an outside review. Skein is not bound by the NPR: it is held to it by choice, to show how a project meets its intent and to prove the templates other organizations use ([classification](classification.md)). So the assurance of NASA-STD-8739.8B is done by the project's own checks and by cross-review, in which no change is reviewed only by its author ([assurance plan](sap.md)). At each release, emanspeaks reviews the changes the coding agents made, and an agent reviews the changes emanspeaks made; an agent's review files its findings as issues and records no review or approval in Skein, which stay emanspeaks's (%[agents.instructions]). A third reviewer, outside both, is GitHub Copilot's code review, of another vendor than the coding agents: it reviews a pull request when emanspeaks requests it, since each review is paid for from a personal plan; reviewing every pull request may come later, when Skein is in maintenance and has fewer changes. The concurrences NASA-STD-8739.8B asks for are emanspeaks's.

%tailoring[TLR-002 deviation submitted tailors=SWE-151,SWE-199 risk="Low: no budget or date is committed against the forecast." mitigation="The forecast is compared with the actuals at each release, and v1.0.0's moving by more than a month goes to emanspeaks to cut the scope or change the parameters (estimates.md)."] **A forecast to v1.0.0, not a budget.** Skein has no budget, no deadline and no full-time staff. Its own plan (#448) gives a forecast of the cost and the schedule to v1.0.0, which commits to nothing; the maintenance after v1.0.0, mostly unscheduled, is not estimated; the cost of assurance is within the project's own effort (TLR-001), not estimated apart; and no requirement sets a time for Skein's performance ([cost and schedule](estimates.md)).

%tailoring[TLR-003 deviation withdrawn tailors=SWE-135,SWE-185 risk="None: withdrawn." mitigation="The coding standard and its analyzers, in CI."] **No static analysis tool.** Withdrawn (#456): the code is held to Skein's [coding standard](coding-standard.md) by codestyle, ziglint and zwanzig, which fail CI on a finding, with zlint advisory.

%tailoring[TLR-004 deviation submitted tailors=SWE-189,SWE-190 risk="Low: code that no requirement needs may go untested." mitigation="Every behavior has a requirement, and every implemented requirement a test that cites it; the code coverage is measured on every CI run, and the code no test reaches is classified at each release."] **No code coverage target yet.** The line coverage of the Zig code is measured and reported since #466 ([test plan](stp.md)), but has no target until a few releases have given data (#448).

%tailoring[TLR-005 deviation approved tailors=SWE-087 risk="Low: a change is seen by a second person only with the rest of its release." mitigation="Each change passes every check before it lands; its pull request lists the choices made without guidance for the reviewer; the release is reviewed as a whole, to a checklist, with its measurements recorded."] **Peer review by the release.** Changes land on `dev` reviewed by their author's checks; the review by another person is the release's, to the checklist of the [peer reviews](peer-reviews.md), which records its measurements.

%tailoring[TLR-006 deviation withdrawn tailors=SWE-084 risk="None: withdrawn." mitigation="Each release has its functional and physical configuration audits."] **No separate configuration audits.** Withdrawn (emanspeaks, 2026-12-08): each release has a functional and a physical configuration audit, held by the release review's reviewers ([configuration management plan](scmp.md)).

%tailoring[TLR-007 deviation withdrawn tailors=SWE-136,SWE-146 risk="None: withdrawn." mitigation="The tools are validated and accepted; the coding agents are generators under SWE-146."] **Tools not accredited.** Withdrawn (emanspeaks, 2026-12-11): the tools are validated and accepted ([development plan](sdp.md), tools), and the coding agents are generators of code under SWE-146 ([configuration management plan](scmp.md), generated code).

%tailoring[TLR-008 deviation withdrawn tailors=SWE-027,SWE-211,SWE-203 risk="None: withdrawn." mitigation="The components are listed, tested to the level of Skein's own code, and their defects watched at each release."] **Components tested through Skein.** Withdrawn (emanspeaks, 2026-12-11): the components are listed with their requirements, licenses and support, tested to the level of Skein's own code (the mermaid check among them), and their defects assessed at each release ([development plan](sdp.md), components).

%tailoring[TLR-009 deviation withdrawn tailors=SWE-156,SWE-159 risk="None: withdrawn." mitigation="A cybersecurity assessment against NIST SP 800-218 and the CWE Top 25, at each release."] **Security assessed as Skein's own risks.** Withdrawn (emanspeaks, 2026-12-11): Skein's cybersecurity is assessed against NIST SP 800-218, which stands in for NASA's policies, with an analysis of its weaknesses against the CWE Top 25, at each release ([cybersecurity assessment](security.md)).

%tailoring[TLR-010 deviation withdrawn tailors=SWE-052,SWE-068,SWE-202 risk="None: withdrawn." mitigation="Each bug carries its severity; each release keeps its test report; Skein traces each bug to the requirements it names (#507)."] **Records kept by the forge.** Withdrawn (emanspeaks, 2026-12-11): each bug carries its severity as a label ([problem reports](problem-reports.md)), each release keeps the results of the run that tested it ([test report](test-report.md)), and Skein traces each bug to the requirements it names (#507).

## Approval

The deviations are approved by signatures on each (`skein approve TLR-001 --as engineering-ta`, and `--as sma-ta`), and the matrix by its review and merge (%[SWE-126], %[SWE-150]).

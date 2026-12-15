+++
document = "SW-EST"
revision = "A"
item = "PRD-03"
maturity = "B"
+++

# Cost estimate and schedule

The software cost estimates (%[SWE-015], %[SWE-151], %[SWE-174]) and schedule (%[SWE-016], %[SWE-018]).

## The plan

Skein plans its own work with its own planning, as its users would (emanspeaks, 2026-12-06, on #441 and #448): the plan is `docs/swe/plan.tjp`, in TaskJuggler's language, which `[schedule] file` in `.skein/config.toml` names and `skein schedule` schedules. Its tasks are the work left to v1.0.0, each naming its issue, and are items of the type `work`; its resources are emanspeaks and the coding agents; its accounts are the services Skein is made with. The question it answers is what it takes to bring Skein to v1.0.0, after which Skein is in maintenance and most work is unscheduled.

Skein has no deadline, no fixed budget and no full-time staff, so the plan gives forecasts, not commitments. The cost estimate model is the plan itself: bottom up, from the effort of each task of the work breakdown, the hours its people have, and the services at their prices, one model as %[SWE-015] asks of a class C project. There is no Center measurement repository to submit planning parameters to, so %[SWE-174] does not apply.

The gate to v1.0.0 is software acceptance (emanspeaks, 2026-12-06, on #448). Its criteria are not written yet: testing has shown that how users work with Skein needs rethinking, and those design questions are tabled. So the work of acceptance is in the plan as placeholders, the kinds of work it will need with a size each, for emanspeaks to cut down: the criteria from users, the rethinking, the test procedures, the testing with users and the release.

## Parameters

| Parameter | Value | Source |
| --- | --- | --- |
| emanspeaks's time | 10 hours a month (`limits { monthlymax 10h }`) | emanspeaks, 2026-12-06, on #448 |
| The coding agents' time | a working week, 40 hours | assumed: the agents work when emanspeaks sets them to, within the subscription's limits |
| The effort of each task | in the plan, in hours, his and the agents' apart | the agents' estimate, from the issue and from those like it done; the placeholders of acceptance for emanspeaks to cut down |
| Claude Max 20x | 200 USD a month | [Anthropic's price](https://support.claude.com/en/articles/11049744-how-much-does-the-max-plan-cost), 2026-12-15 (emanspeaks, 2026-12-13, on #448) |
| GitHub Copilot Pro | 10 USD a month | [GitHub's plans](https://docs.github.com/en/copilot/get-started/plans), 2026-12-15 |
| Azure Artifact Signing, Basic | 9.99 USD a month | [Microsoft's page](https://azure.microsoft.com/en-us/products/artifact-signing), 2026-12-15 |
| Apple Developer Program | 99 USD a year, booked in January | [Apple's memberships](https://developer.apple.com/support/compare-memberships), 2026-12-15; the renewal day assumed |
| Chasing Daylight's hosting | nothing, in kind | an account of its own, to be filled in if it charges (emanspeaks, 2026-12-06, on #448) |

The services are booked to their accounts on the first of each month (`credits`), from January 2027 to the month v1.0.0 is forecast in. They are public, and the repository already shows them; a cost it did not show would go into a private line item instead (emanspeaks, 2026-12-06, on #448).

## The estimate

As of 2026-12-15:

- **Effort:** 40 hours of emanspeaks's and 246 of the agents'.
- **Cost:** 978.96 USD of services, January to April 2027: Claude 800.00, Copilot 40.00, code signing 138.96 (Azure 39.96, Apple 99.00), hosting nothing (`skein cost`).
- **Schedule:** v0.3.0 released on 2027-01-05, and v1.0.0 on 2027-04-02.

emanspeaks's hours set the pace, not the agents': most of his work (answers, approvals, the criteria, the design questions, the release) waits on his ten hours a month, while the agents are booked for about two fifths of their hours. `skein load` shows each one's hours week by week, and a Gantt chart of the type `work` (`gantt work by=assignee`) the schedule as it stands.

## Uncertainty and risk

The estimate is uncertain in this order (%[SWE-151]):

- **Acceptance:** its criteria are not written and the size of the rethinking is unknown; its placeholders (120 agent hours, 31 of emanspeaks's) are the largest part of the estimate and its least known.
- **emanspeaks's hours:** a month with fewer than ten moves v1.0.0 by about as much; a month with more moves it in. Each of his hours moves the forecast far more than an agent's.
- **The rest of v0.3.0:** five issues wait on his answers to questions about TaskJuggler's scheduling (#474, #476, #477, #574, #588); their answers may make the work larger.
- **Prices:** a change of the subscriptions' prices changes the cost, not the schedule.

The security work (the threat assessments and the security issues) is in the issues like any other work, and so in the estimate.

## What is not estimated

Recorded with its reason in the [Requirements Mapping Matrix](rmm.md) (TLR-002): Skein has no budget and commits to no date, so the forecast is never a commitment; the estimate covers the work to v1.0.0, not the maintenance after it, which is mostly unscheduled; and the cost of software assurance is within the project's own effort (TLR-001), not estimated apart.

## The forecast against the actual

At each release, an agent compares the forecast with what happened, and brings the plan up to date (%[SWE-024], %[SWE-093]):

1. **The actuals:** the release's date; the issues of its milestone done, and those the plan has that are not; the hours emanspeaks gave Skein each month since the last release, as he gives them; and what the services cost, from their invoices. The agents' effort is not metered, so their tasks are measured by when they were done.
2. **Against the forecast:** the release's date against the forecast's; and v1.0.0's forecast now against the last. The release's tag is the plan as it was, so `gantt work baseline=vX.Y.Z` shows how each task has moved since.
3. **The plan brought up to date:** the tasks done are taken out, the new issues put in, the efforts estimated again where the work has shown them wrong, the prices checked, and the credits carried to the month v1.0.0 is now forecast in; then `skein schedule`, and the estimate above written again.
4. **A row below**, and a comment on the release's pull request with it.
5. **Acted on:** when v1.0.0 has moved by more than a month since the last release, or emanspeaks has given fewer hours than the plan has him for, the agent asks emanspeaks, in an issue, to cut the scope or change the parameters.

| As of | v0.3.0 | v1.0.0 | Effort, his and the agents' | Cost | Note |
| --- | --- | --- | --- | --- | --- |
| 2026-12-15 | 2027-01-05 | 2027-04-02 | 40 h, 246 h | 978.96 USD | The first forecast (#448). |

## Schedule

The schedule is the plan's forecast, with the order of the [Skein Roadmap](https://github.com/orgs/chasingdaylight/projects/1) between releases: every open issue is in it, at its place, with the milestone of the release it goes into, and the first row not done is next. A release is made when its milestone's issues are done and emanspeaks merges it, not on its forecast date. The status of the work is reviewed with him as issues and pull requests (%[SWE-018]); Skein has no suppliers whose schedules to gather (%[SWE-046]), and no system schedule, hardware or other project to coordinate with (%[SWE-016]).

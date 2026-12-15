+++
document = "SW-PEER"
revision = "A"
+++

# Peer reviews and inspections

The peer reviews of Skein's requirements, plans, design, code and test procedures (%[SWE-087], %[SWE-088], %[SWE-089]), after handbook topic 5.03.

## Each review

Every change is a pull request, and its description is the review's record: what changed and why, the checks run, and the choices made without guidance, for the reviewer to weigh. A change lands on `dev` once its checks pass; the review that decides is the release's: emanspeaks reviews the pull request from `dev` to `main`, with all its changes and its CI run, and merges it or asks for changes. The changes emanspeaks made himself are reviewed by an agent before that merge, so that no change is reviewed only by its author: the agent lists what it reviewed on the pull request, and files each finding as an issue, which is settled before the release or moved to the next one by emanspeaks. An agent records no review or approval with Skein (%[agents.instructions]).

GitHub Copilot's code review is a third reviewer, outside both authors: it reviews a pull request when emanspeaks requests it, not every one, since each review is paid for from a personal plan; an agent may suggest it in a pull request's description, for a change to sign-in, signing, releases or records. Its comments are triaged at the release: an agent proposes, for each, an issue or why it needs none, and emanspeaks decides. Reviewing every pull request may come later, when Skein is in maintenance and has fewer changes.

A change to the design or to a requirement is reviewed in the same way, in the pull request that makes it.

Requirements, plans, design, code and tests are reviewed together, since one pull request changes them together. Skein does not record its own requirements' reviews with `skein review` or approve them with `skein approve`: approvals are people's (`agents.instructions`), and merging a pull request accepts its requirements.

## Checklists and criteria

Each change's own review is its checks: those of the [test plan](stp.md) pass before it lands, and it is held to the repository's `CLAUDE.md` (requirements and tests, code style, commits) and its pull request's own sections. The review by another person is the release's, held to the checklist below (%[SWE-088]).

**Participants:** emanspeaks reviews the changes the coding agents made; an agent reviews the changes emanspeaks made; GitHub Copilot reviews a pull request when emanspeaks requests it.

**Entry criteria:** the milestone's issues are done, or moved to the next milestone by emanspeaks; CI of the pull request from `dev` to `main` passes; the agent's review of emanspeaks's changes is posted on it, its findings filed.

**The checklist**, for the changes of the release:

1. **Requirements:** every change to what Skein does changed its requirement in the same pull request; every new requirement is cited by a test; `skein coverage --profile implemented` lists only the known exceptions.
2. **Design:** what changed how Skein is built is in the [design](design.md), and every new requirement is satisfied by a component.
3. **Code:** the static analysis and the coding standard's checks pass; the code no test reaches or compiles, from the `coverage` artifact of the pull request's CI run, is classified by an agent as a requirement missing, a test missing, dead code or deactivated code, with an issue filed for each, and emanspeaks decides each (%[SWE-190]).
4. **Tests:** each fixed defect has a test that would have found it; the line coverage, recorded below, is not lower than the last release's without a reason.
5. **Choices made without guidance:** each listed in the release's pull requests is accepted, or becomes an issue.
6. **Exposure:** a change to sign-in, signing, releases or records had a second look (Copilot's review, or the reviewer's own close reading).
7. **Documents:** the user documentation and these documents say what the release does; the rows of the [Requirements Mapping Matrix](rmm.md) and the deviations still describe the practice.
8. **Configuration audits:** the functional audit of the [configuration management plan](scmp.md) is posted on the pull request; the physical one follows the release.
9. **Components:** `tools/agent/components.sh` is posted on the pull request; each advisory against a pinned version, and each newer release whose notes name a fix that reaches Skein, is an issue ([development plan](sdp.md), components).
10. **Security:** the [cybersecurity assessment](security.md) is read again for what the release changed: its attack surfaces, weaknesses and practices; its record gets the release's row.

**Exit criteria:** every finding is an issue, fixed before the release or moved to the next milestone by emanspeaks; then the pull request is merged.

## Measurements

Each release review records one row here (%[SWE-089]): the agent adds it, with emanspeaks's own figures from him. The time is a rough estimate, in hours; the findings are the issues filed by the review, and those closed before the release; the agents' pull requests, and the findings in them, measure the use of the coding agents as generators (%[SWE-146]); the line coverage is the Coverage job's figure for `src/` (%[SWE-189]).

| Release | Reviewers | Pull requests | By agents | Time (hours) | Findings filed | In agents' changes | Closed before the release | Line coverage |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |

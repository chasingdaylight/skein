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

The entry criteria of a review are the checks of the [test plan](stp.md), which pass before a change lands. The rules a change is held to are the repository's `CLAUDE.md` (requirements and tests, code style, commits) and the pull request's own sections. No time spent, participants or defects by type are recorded per review beyond what the pull request shows (%[SWE-089]): a departure recorded in the [Requirements Mapping Matrix](rmm.md).

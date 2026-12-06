+++
document = "SW-PEER"
revision = "A"
+++

# Peer reviews and inspections

The peer reviews of Skein's requirements, plans, design, code and test procedures (%[SWE-087], %[SWE-088], %[SWE-089]), after handbook topic 5.03.

## Each review

Every change is a pull request, and its description is the review's record: what changed and why, the checks run, and the choices made without guidance, for the reviewer to weigh. A change lands on `dev` once its checks pass; the review that decides is the release's: emanspeaks reviews the pull request from `dev` to `main`, with all its changes and its CI run, and merges it or asks for changes. A change to the design or to a requirement is reviewed in the same way, in the pull request that makes it.

Requirements, plans, design, code and tests are reviewed together, since one pull request changes them together. Skein does not record its own requirements' reviews with `skein review` or approve them with `skein approve`: approvals are people's (`agents.instructions`), and merging a pull request accepts its requirements.

## Checklists and criteria

The entry criteria of a review are the checks of the [test plan](stp.md), which pass before a change lands. The rules a change is held to are the repository's `CLAUDE.md` (requirements and tests, code style, commits) and the pull request's own sections. No time spent, participants or defects by type are recorded per review beyond what the pull request shows (%[SWE-089]): a departure recorded in the [Requirements Mapping Matrix](rmm.md).

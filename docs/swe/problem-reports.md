+++
document = "SW-PR"
revision = "A"
+++

# Problem reports and non-conformances

Skein's non-conformances, tracked to closure (%[SWE-201]), with their severity (%[SWE-202]), after handbook topic 5.01. Each is an issue on GitHub ([`chasingdaylight/skein`](https://github.com/chasingdaylight/skein/issues)), labeled `bug`, rather than an item of the type `nonconformance`: the forge already keeps who found it, when, the discussion, the pull request that mends it and the release that ships the fix.

## What an issue records

The problem and how to see it, the version or commit it was found in, who found it and when (the issue's author and date), its analysis and the action taken (its comments and the pull request that closes it), and its release (the milestone). A problem found in a tool or a component Skein uses is an issue too, labeled `upstream: NAME`, with its workaround and how to back it out (%[SWE-203]).

## Severity

Skein is not safety-critical, so no problem can reach the first two of %[SWE-202]'s levels (loss of life or vehicle; mission success). The other two:

- **3:** a wrong result a user can see and work around, or a command that fails.
- **4:** anything else: wording, layout, a message that could be clearer.

A wrong result a user cannot see (a missing trace counted as present, a change not reported) is level 3 too, since a project may rely on it, and so is a security weakness ([cybersecurity assessment](security.md)). Each issue labeled `bug` carries its level as a label, `severity: 3` or `severity: 4`, given when it is filed (`tools/agent/file-issue.sh --bug LEVEL`), and weighed when the issue is placed in the Roadmap's order; the functional audit of each release lists a bug of its milestone without one (emanspeaks, 2026-12-11). A bug names the requirements it is against in a line of its body, `Requirements: ID, ...` (`none` when no requirement covers it: a requirement is missing), as the issue form asks; Skein reads it (`[forge]` in `.skein/config.toml`) and shows the bug in the trace of each, and the functional audit lists a bug of the milestone that names none (#507).

## Closure

An issue is closed by the pull request that mends it, with a test that would have failed before; the fix ships in the next release, whose notes list it under "Fixes" (its pull request is labeled `fix`).

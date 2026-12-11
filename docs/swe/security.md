+++
document = "SW-SEC"
revision = "A"
item = "PRD-45"
maturity = "B"
+++

# Cybersecurity assessment

Skein's cybersecurity assessment (%[SWE-156]) and its analysis of security vulnerabilities and weaknesses (%[SWE-159]): what can reach Skein, the weaknesses that could apply there, how each is mitigated, and the requirement and test that show it, or the issue that tracks it. The risks that follow from it are in the [risks](risks.md) (%[SWE-154]).

**Baseline.** NASA's security policies (NPR 2810.1 and the Center's) do not reach a tool made outside NASA, so NIST SP 800-218, the Secure Software Development Framework (SSDF) version 1.1 (February 2022), stands in for them, as the handbook's reading of SWE-156 suggests (emanspeaks, 2026-12-11). Its draft successor, SSDF 1.2 (SP 800-218 Rev. 1, initial public draft of 2025-12-17), is taken in when it is final. The weaknesses are MITRE's CWE Top 25 of 2025, with the others the analysis found.

**When.** The assessment is read again at each release review (item 10 of the [checklist](peer-reviews.md)): the surfaces and weaknesses below for what the release changed, and the practices for what no longer holds. Each finding is an issue labeled `bug`, settled before the release or moved to the next milestone by emanspeaks; its fix comes with a test that would have found it. The first assessment, of 2026-12-11 for v0.3.0, was a reading of the code by a coding agent, which confirmed its worst findings on throwaway projects with the build of the day.

## Attack surfaces

What Skein reads or answers that someone other than its user may control (SSDF PW.1.1):

1. **A repository's files**, read by every command: `.skein/` (configuration, types, links, `network.toml`), the documents and item files. Skein is run on repositories it does not control: in CI on pull requests, by the GitHub Action, in editors.
2. **`skein lsp`**, over standard input and output from the editor; it reads and writes the project's files on the editor's requests.
3. **`skein serve`**: an HTTP server, local by default; in team mode, on a network behind a sign-in (%[serve.sign-in]).
4. **Rendered HTML**: `skein render`'s files, the documentation site with its edit mode, and the pages of `skein serve`, which show the project's text to whoever opens them.
5. **`skein mcp`**, for AI agents, which may act on text they read.
6. **The VS Code extension**: its webviews, the programs it runs, and workspaces VS Code does not trust.
7. **The GitHub Action and the workflows**: what runs with tokens and secrets.
8. **The release supply chain**: what goes into a release, and how its users check what they get.

## Weaknesses

The CWE Top 25 of 2025, in its order, then the others found. "Mitigation" is what the code does; "Shown by" the requirement that states it, whose tests cite it; "Finding" the issue for what is not yet done.

| Rank | Weakness | Where | Mitigation | Shown by | Finding |
| --- | --- | --- | --- | --- | --- |
| 1 | CWE-79 Cross-site scripting | 4, 6 | Text and attributes are escaped; the webviews allow only their own scripts (`default-src 'none'` and a nonce). Raw HTML and any link scheme pass through by requirement, and pages send no Content-Security-Policy. | %[html.inline], %[vscode.views] | #499 |
| 2 | CWE-89 SQL injection | none | Skein has no database. | | |
| 3 | CWE-352 Cross-site request forgery | 3 | A change needs the `x-skein` header, which a cross-site page cannot send without a preflight the server refuses; the `Host` header is checked; the session cookie is HTTP-only and `SameSite=Lax`. The sign-in itself can be forged. | %[serve.local], %[serve.sessions] | #505 |
| 4 | CWE-862 Missing authorization | 3, 5 | `skein mcp` has no tool to approve; in team mode, anyone signed in may change anything. | %[mcp.tools] | #497 |
| 5 | CWE-787 Out-of-bounds write | all | Zig's slices carry their lengths, and native releases are built ReleaseSafe, so an out-of-bounds access stops the program instead of corrupting memory; the WebAssembly build runs in the browser's sandbox. | the release build ([configuration management plan](scmp.md)) | #494 |
| 6 | CWE-22 Path traversal | 1, 2, 3 | Paths in the configuration are refused when absolute or with `..`; edits and sources of `skein serve` are checked to be the project's. A new item's document is not; nor are images of `--format document`, or a source that is a symbolic link. | %[project.paths], %[serve.edit] | #498, #505 |
| 7 | CWE-416 Use after free | all | Memory is held in arenas per command and per request; the tests run with an allocator that reports leaks and double frees. Zig does not detect every use after free. | the test suite | #456, #494 |
| 8 | CWE-125 Out-of-bounds read | all | As CWE-787. | | #494 |
| 9 | CWE-78 OS command injection | 1, 6 | No shell anywhere: git and the extension's runs take their arguments as vectors (`execFile`). | %[principle.git-only] | |
| 10 | CWE-94 Code injection | 7 | No `${{ }}` inside a workflow's `run:`, all through `env:`; triggers are `pull_request`, never `pull_request_target`; tokens are read-only except in the release jobs. | | #504 |
| 11 | CWE-120 Buffer copy without checking size | all | As CWE-787. | | |
| 12 | CWE-434 Unrestricted upload | 3 | Nothing is uploaded; saves are text into the project's own sources. | %[serve.edit] | #498 |
| 13 | CWE-476 Null dereference | all | Zig's optionals must be handled; a forced unwrap stops a safe build. | | #453 |
| 14 | CWE-121 Stack overflow | 1, 2, 3 | Safe builds; XML is read to a depth of 256. TOML arrays and Markdown block quotes nest without a limit, and a deep enough file crashes Skein. | | #501 |
| 15 | CWE-502 Deserialization of untrusted data | 1 | Files are read into fixed types; nothing is built from a name the file gives. | | |
| 16 | CWE-122 Heap overflow | all | As CWE-787. | | |
| 17 | CWE-863 Incorrect authorization | 3 | A type may name its approvers; otherwise anyone signed in may approve. | %[approval.approvers] | #497 |
| 18 | CWE-20 Improper input validation | 1, 2, 3 | A file that cannot be read is an error, never a panic (`CLAUDE.md`); files are read to 64 MiB at most. A repository's URL and pinned commit are not checked. | %[project.paths] | #496, #494 |
| 19 | CWE-284 Improper access control | 3, 6 | `skein serve` answers only this computer unless a sign-in is set up; the extension starts the server only in a trusted workspace, and `skein.path` is a setting a workspace cannot set. Two runs of Skein in the extension do not wait for trust. | %[serve.sign-in], %[vscode.server] | #502 |
| 20 | CWE-200 Exposure of sensitive information | 1, 3 | Pages are readable by anyone in team mode, by design; a failed sign-in is logged without its code, token or secret. A forge token can go to a host the repository names. | %[serve.sign-in] | #503 |
| 21 | CWE-306 Missing authentication | 3 | A change or approval is refused unless someone is signed in. | %[serve.sign-in] | |
| 22 | CWE-918 Server-side request forgery | 1 | Redirects are not followed; Skein fetches only the repositories a project declares. The forge's URL comes from the repository. | %[network.fetched], %[forge.check] | #503 |
| 23 | CWE-77 Command injection | 1 | As CWE-78; but a repository's URL reaches git as an option. | | #496 |
| 24 | CWE-639 Authorization bypass through a key | 3 | A change of `skein serve` can be merged, pushed or abandoned by anyone signed in, not only its author. | | #497 |
| 25 | CWE-770 Allocation without limits | 1, 3 | Files to 64 MiB; at most 1000 sign-ins pending. A request's body is read before the sign-in is checked, and connections have no timeout. | %[serve.sessions] | #500 |
| | CWE-88 Argument injection | 1 | A repository's URL that starts with `-` reaches `git fetch` as an option and can run a command. | | #496 |
| | CWE-113, CWE-601 Header injection, open redirect | 3 | The sign-in's `back` parameter can hold a CR LF, which stops the server, or `/\`, which leaves it. | | #500 |
| | CWE-1021 Framing | 3, 4 | No page forbids being framed by another site. | | #499 |
| | CWE-522 Credentials sent insecurely | 1 | As CWE-918. | | #503 |
| | CWE-829, CWE-494 Untrusted functionality, download without integrity check | 6, 7 | `setup-zig`, Azure's signing and the attestations are pinned to commits; other actions by tag. The Action does not check the release it downloads. | | #502, #504 |
| | CWE-338, CWE-345 Weak randomness, insufficient verification | 3, 5 | `skein serve`'s secure random has a fallback that is not; an agent's test result can name a person. | | #505 |

## Practices

How Skein meets each practice of the SSDF (SWE-156), in its order. A practice not met is an issue.

| Practice | How | Finding |
| --- | --- | --- |
| PO.1 Security requirements | The requirements state the security behaviors (sign-in, local serving, paths, trust); the rules for the work (secrets never in a repository, tokens read inside scripts) are in `CLAUDE.md`; this assessment is their analysis. | |
| PO.2 Roles, training, commitment | One maintainer, emanspeaks, who accepted this baseline (2026-12-11), and coding agents, whose instructions (`CLAUDE.md`) carry the secure coding rules ([development plan](sdp.md)). | |
| PO.3 Toolchains | Pinned and validated tools ([development plan](sdp.md), tools); CI keeps its logs, the release's sums and attestations. | |
| PO.4 Criteria for security checks | A change lands only when its checks pass; a release only when its CI passes and its review's checklist, this assessment among it, is done. | |
| PO.5 Secure environments | CI runs on GitHub's hosted runners, a fresh machine per job; secret scanning with push protection is on; the agents' GitHub access is an app's, with tokens that last an hour. | |
| PS.1 Protect the code | `main` takes only pull requests whose CI passed; neither `main` nor `dev` can be deleted or rewritten. | |
| PS.2 Integrity of releases | Each release has `SHA256SUMS`, its GPG signature and GitHub's attestations, and code-signed programs ([configuration management plan](scmp.md)). The Action does not check what it downloads. | #504 |
| PS.3 Archive and provenance | Releases and their tags stay on GitHub; the attestations are their provenance. A software bill of materials is to come. | #493 |
| PW.1 Design for security | The surfaces above; local by default; no shell; nothing fetched at build or run time but the repositories a project declares. | |
| PW.2 Design review | The release review, by someone other than the author of each change, with this assessment; Copilot's review for changes to sign-in, signing and releases ([peer reviews](peer-reviews.md)). | |
| PW.4 Components | The components are listed, tested and watched ([development plan](sdp.md), components; `tools/agent/components.sh`). | |
| PW.5 Secure coding | The coding rules of `CLAUDE.md`; a coding standard of Skein's own is to come. | #455 |
| PW.6 Build settings | Native releases ReleaseSafe; the pinned official Zig; no dependency fetched at build. | |
| PW.7 Code review and analysis | The release review; static analysis is to come. | #456 |
| PW.8 Testing | The test suite on five platforms, with tests for each mitigation's requirement; fuzzing is to come. | #494 |
| PW.9 Secure defaults | `skein serve` answers only this computer unless a sign-in is set up; the extension waits for the workspace to be trusted; `skein.path` cannot be set by a workspace. | #502 |
| RV.1 Find vulnerabilities | Reports in private through GitHub (`SECURITY.md`, on since 2026-12-11); the components' advisories at each release; this assessment. | |
| RV.2 Assess and remediate | Each vulnerability is an issue labeled `bug`, ordered on the Roadmap by its severity. | |
| RV.3 Root causes | Each fix comes with a test that would have found it; a weakness found twice is fixed for its whole class (one gate for every git call, say) and added to this assessment. | |

## Record

| Release | Assessed by | Findings | Open at the release |
| --- | --- | --- | --- |
| v0.3.0 | a coding agent, 2026-12-11; read by the release review | #496 to #505 | |

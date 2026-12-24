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
| 1 | CWE-79 Cross-site scripting | 4, 6 | Text and attributes are escaped; links and images go only to `http`, `https`, `mailto`, relative addresses and `skein`. Raw HTML passes through by requirement, but every page carries a Content-Security-Policy that runs only the site's scripts and Skein's own, by hash; the webviews allow only their own scripts (`default-src 'none'` and a nonce). | %[html.inline], %[render.site.policy], %[serve.policy], %[vscode.views] | |
| 2 | CWE-89 SQL injection | none | Skein has no database. | | |
| 3 | CWE-352 Cross-site request forgery | 3 | A change needs the `x-skein` header, which a cross-site page cannot send without a preflight the server refuses; the `Host` header is checked; the session cookie is HTTP-only and `SameSite=Lax`. A sign-in must come back to the browser that began it, which holds its state in a cookie. | %[serve.local], %[serve.sessions], %[serve.sign-in] | |
| 4 | CWE-862 Missing authorization | 3, 5 | `skein mcp` has no tool to approve. In team mode, a change needs the forge's permission to push to the repository and, when `[serve] editors` lists anyone, to be one of them, read from the checkout that serves. | %[mcp.tools], %[serve.access] | |
| 5 | CWE-787 Out-of-bounds write | all | Zig's slices carry their lengths, and native releases are built ReleaseSafe, so an out-of-bounds access stops the program instead of corrupting memory; the WebAssembly build runs in the browser's sandbox. The readers of what comes from outside are fuzzed in a safe build, where such an access stops the test. | the release build ([configuration management plan](scmp.md)); %[principle.any-input] | |
| 6 | CWE-22 Path traversal | 1, 2, 3 | Paths in the configuration are refused when absolute or with `..`. Edits, sources and a new item's document, from `skein serve` or the language server, must be Markdown files of the project's sources. Images of `--format document` are embedded only from inside the project; a source that a link takes outside it is refused. | %[project.paths], %[serve.edit], %[lsp.forms], %[render.documents], %[items.sources] | |
| 7 | CWE-416 Use after free | all | Memory is held in arenas per command and per request; the tests run with an allocator that reports leaks and double frees. Zig does not detect every use after free; the fuzz tests run each input with that allocator. | the test suite; zwanzig's engines ([coding standard](coding-standard.md)); %[principle.any-input] | |
| 8 | CWE-125 Out-of-bounds read | all | As CWE-787. | %[principle.any-input] | |
| 9 | CWE-78 OS command injection | 1, 6 | No shell anywhere: git and the extension's runs take their arguments as vectors (`execFile`). | %[principle.git-only] | |
| 10 | CWE-94 Code injection | 7 | No `${{ }}` inside a workflow's `run:`, all through `env:`; triggers are `pull_request`, never `pull_request_target`; tokens are read-only except in the release jobs; every action is pinned to a commit. | | |
| 11 | CWE-120 Buffer copy without checking size | all | As CWE-787. | | |
| 12 | CWE-434 Unrestricted upload | 3 | Nothing is uploaded; saves and new items are text into the project's own sources. | %[serve.edit], %[lsp.forms] | |
| 13 | CWE-476 Null dereference | all | Zig's optionals must be handled; a forced unwrap stops a safe build. Each one left is one the code proves present, with the reason beside it for zwanzig; the tests fail on an unexpected null rather than stop. | zwanzig's `optional-unwrap`, in CI ([coding standard](coding-standard.md)) | |
| 14 | CWE-121 Stack overflow | 1, 2, 3 | Safe builds; every recursive reader stops at a depth of 256: XML, TOML, Doorstop YAML, the items in Markdown lists, and Markdown rendered as HTML. | %[project.toml.diagnostics], %[items.list-entries], %[html.blocks], %[html.inline] | |
| 15 | CWE-502 Deserialization of untrusted data | 1 | Files are read into fixed types; nothing is built from a name the file gives. | | |
| 16 | CWE-122 Heap overflow | all | As CWE-787. | | |
| 17 | CWE-863 Incorrect authorization | 3 | A type may name its approvers; in team mode, approving also needs the permission of CWE-862. | %[approval.approvers], %[serve.access] | |
| 18 | CWE-20 Improper input validation | 1, 2, 3 | A file that cannot be read is an error, never a panic (`CLAUDE.md`); files are read to 64 MiB at most; a repository's URL and ref must have one of the forms git cannot read as an option, and a pinned commit must be a whole hash. The readers of a repository's files, an editor's messages and `skein serve`'s requests are fuzzed. | %[project.paths], %[network.declared], %[network.record], %[principle.any-input] | |
| 19 | CWE-284 Improper access control | 3, 6 | `skein serve` answers only this computer unless a sign-in is set up; the extension runs Skein only in a trusted workspace, in a folder on disk, and `skein.path` is a setting a workspace cannot set. | %[serve.sign-in], %[vscode.server] | |
| 20 | CWE-200 Exposure of sensitive information | 1, 3 | Pages are readable by anyone in team mode, by design; a failed sign-in is logged without its code, token or secret. A forge token goes only over https, to the forge's public server or the one the environment names; Jama's credentials only to the server `JAMA_URL` names. | %[serve.sign-in], %[forge.token-host], %[forge.jama-host] | |
| 21 | CWE-306 Missing authentication | 3 | A change or approval is refused unless someone is signed in. | %[serve.sign-in] | |
| 22 | CWE-918 Server-side request forgery | 1 | Redirects are not followed; Skein fetches only the repositories a project declares, and sends a forge token or Jama's credentials only as CWE-200 says. | %[network.fetched], %[forge.check], %[forge.token-host], %[forge.jama-host] | |
| 23 | CWE-77 Command injection | 1 | As CWE-78 and CWE-88. | %[network.fetched] | |
| 24 | CWE-639 Authorization bypass through a key | 3 | A change of `skein serve` can be merged, proposed or abandoned only by the person who started it or one of `[serve] maintainers`. | %[serve.access] | |
| 25 | CWE-770 Allocation without limits | 1, 3 | Files to 64 MiB; at most 1000 sign-ins pending. A request's sender and sign-in are checked before its body is read; bodies are read to 64 KiB, or 64 MiB for a file's text; reading a request and sending its answer each have a deadline. | %[serve.sessions], %[serve.sign-in] | |
| | CWE-88 Argument injection | 1 | A URL or ref that git could read as an option, or a `TRANSPORT::` address, is refused at its line; addresses and refspecs reach git after `--end-of-options`; a revision never starts with `-`. | %[network.declared], %[network.record], %[network.fetched] | |
| | CWE-113, CWE-601 Header injection, open redirect | 3 | A sign-in returns only to a page of the server's own: one `/` first, never `//`, no backslash or control character. | %[serve.sign-in] | |
| | CWE-1021 Framing | 3, 4 | `skein serve`'s pages forbid being framed (`frame-ancestors 'none'`). A rendered site's policy is in a `<meta>`, where framing cannot be forbidden: the server that hosts it must send the header. | %[serve.policy] | |
| | CWE-522 Credentials sent insecurely | 1 | As CWE-918. | %[forge.token-host], %[forge.jama-host] | |
| | CWE-829, CWE-494 Untrusted functionality, download without integrity check | 6, 7 | Every action is pinned to a commit. The Action checks the release it downloads (its sum, and the sums' signature against the key in its own checkout or GitHub's attestation) and prints in Chrome's sandbox, outside it only with a warning. | %[ci.engineering-docs] | |
| | CWE-338, CWE-345 Weak randomness, insufficient verification | 3, 5, 6 | `skein serve`'s states and session tokens come only from the system's secure random, and the webviews' nonces from `node:crypto`; a test result recorded through `skein mcp` is recorded as an agent's. | %[serve.sign-in], %[mcp.tools] | |

## Practices

How Skein meets each practice of the SSDF (SWE-156), in its order. A practice not met is an issue.

| Practice | How | Finding |
| --- | --- | --- |
| PO.1 Security requirements | The requirements state the security behaviors (sign-in, local serving, paths, trust); the rules for the work (secrets never in a repository, tokens read inside scripts) are in `CLAUDE.md`; this assessment is their analysis. | |
| PO.2 Roles, training, commitment | One maintainer, emanspeaks, who accepted this baseline (2026-12-11), and coding agents, whose instructions (`CLAUDE.md`) carry the secure coding rules ([development plan](sdp.md)). | |
| PO.3 Toolchains | Pinned and validated tools ([development plan](sdp.md), tools); CI keeps its logs, the release's sums and attestations. | |
| PO.4 Criteria for security checks | A change lands only when its checks pass; a release only when its CI passes and its review's checklist, this assessment among it, is done. | |
| PO.5 Secure environments | CI runs on GitHub's hosted runners, a fresh machine per job, except a macOS test leg while its switch (`MACOS_ARM64_RUNNER`, `MACOS_X64_RUNNER`) is on: that leg runs on emanspeaks's Mac minis as a self-hosted runner, never for a pull request from a fork, with its caches in the job's temporary directory and its working directory cleaned after it; with every action pinned to a commit; secret scanning with push protection is on; the agents' GitHub access is an app's, with tokens that last an hour. | |
| PS.1 Protect the code | `main` takes only pull requests whose CI passed; neither `main` nor `dev` can be deleted or rewritten. | |
| PS.2 Integrity of releases | Each release has `SHA256SUMS`, its GPG signature and GitHub's attestations, and code-signed programs ([configuration management plan](scmp.md)); its notes say what it is not signed with. The Action checks what it downloads, and `tools/verify-release.sh` does the same for anyone. | |
| PS.3 Archive and provenance | Releases and their tags stay on GitHub; the attestations are their provenance. Each release carries its software bill of materials in SPDX 2.3, summed and attested with its files, which names every component that ships (%[release.sbom]). | |
| PW.1 Design for security | The surfaces above; local by default; no shell; nothing fetched at build or run time but the repositories a project declares. | |
| PW.2 Design review | The release review, by someone other than the author of each change, with this assessment; Copilot's review for changes to sign-in, signing and releases ([peer reviews](peer-reviews.md)). | |
| PW.4 Components | The components are listed, tested and watched ([development plan](sdp.md), components; `tools/agent/components.sh`). | |
| PW.5 Secure coding | The [coding standard](coding-standard.md), each rule with the weakness it guards against. | |
| PW.6 Build settings | Native releases ReleaseSafe; the pinned official Zig; no dependency fetched at build. | |
| PW.7 Code review and analysis | The release review; the analyzers of the [coding standard](coding-standard.md), in CI. | |
| PW.8 Testing | The test suite on five platforms, with tests for each mitigation's requirement; the fuzz tests of the readers in every CI run (%[principle.any-input]). | |
| PW.9 Secure defaults | `skein serve` answers only this computer unless a sign-in is set up, and in team mode only those the forge lets push may change anything; pages carry a Content-Security-Policy; the extension runs Skein only in a trusted workspace; `skein.path` cannot be set by a workspace. | |
| RV.1 Find vulnerabilities | Reports in private through GitHub (`SECURITY.md`, on since 2026-12-11); the components' advisories at each release; this assessment. | |
| RV.2 Assess and remediate | Each vulnerability is an issue labeled `bug`, ordered on the Roadmap by its severity. | |
| RV.3 Root causes | Each fix comes with a test that would have found it; a weakness found twice is fixed for its whole class (one gate for every git call, say) and added to this assessment. | |

## Record

| Release | Assessed by | Findings | Open at the release |
| --- | --- | --- | --- |
| v0.3.0 | a coding agent, 2026-12-11; read by the release review | #496 to #505, and #520 (found while fixing #503), fixed 2026-12-12 | |

+++
document = "SW-RISK"
revision = "A"
item = "PRD-21"
maturity = "B"
+++

# Software risks

Skein's risks, with their mitigations (%[SWE-086]), the security risks among them (%[SWE-154], %[SWE-156]). This list is reviewed with each release; a risk that becomes a problem becomes an issue. Skein is not part of a NASA program, so its risks are managed here, not under NPR 8000.4.

| Risk | Likelihood | Consequence | Mitigation | Status |
| --- | --- | --- | --- | --- |
| One maintainer: his absence stops releases and decisions. | Medium | High | Everything is in the repository, under the MIT license: the code, the design, the requirements, these plans and the agents' instructions; anyone can carry it on. | Open |
| Assurance is not independent of development ([assurance plan](sap.md)). | Certain | Medium | The checks are automated and run on every change; each release is reviewed as a whole; a project that relies on Skein accredits it as a tool. | Accepted |
| A coding agent's change is wrong in a way the tests do not catch. | Medium | Medium | Every behavior has a requirement and a test that cites it; the checks run before every landing; the agents' rules, and the mistakes made before, are written in `CLAUDE.md`; the release is reviewed by emanspeaks. | Open |
| A release breaks existing projects' records, configuration or commands. | Low | High | `principle.compatible`: a migration or a warning with the command that mends it, the change marked **Breaking**, and a minor release. | Open |
| A dependency or a release file is tampered with (security). | Low | High | Nothing is fetched to build or run the program; Zig is a pinned official release; copied code is read before it goes in; the extension's packages are audited on every change; the release files are summed, signed and attested, and the programs code-signed. | Open |
| `skein serve` for a team is reached by someone it should not let in (security). | Low | High | On any address but the computer's own, `skein serve` refuses to start without a way to sign in: a proxy the team runs, or the forge's own sign-in (`serve.sign-in`); it keeps no passwords, and every save is a commit with the name of the person signed in (`serve.team`). | Open |
| A repository Skein is run on attacks the person or CI that runs it: through its configuration, its text in rendered pages, or a `skein serve` it is behind (security). | Medium | High | The [cybersecurity assessment](security.md), at each release, with each weakness found an issue; until #496 to #505 are fixed, run Skein only on repositories you trust, and `skein serve` for a team only among people you trust. | Open |
| A forge changes its API, and an adapter stops working. | Medium | Medium | The adapters are apart from the core; the tests use fakes of each API, and the live behavior is checked against a real account when it changes. | Open |
| A new Zig release changes the language or its library. | High | Low | Zig is pinned, and moved to a new release as a change of its own, with every place that names it. | Open |
| CI's logs expire, and with them the record of a release's test run. | Certain | Low | A release exists only if its tests passed; its tag, notes and checks stay. | Accepted |

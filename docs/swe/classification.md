+++
document = "SW-CLASS"
revision = "A"
item = "PRD-31"
maturity = "B"
+++

# Software classification and safety-criticality

The record of each software system's class (%[SWE-020]) and safety-criticality (%[SWE-205]), kept as a software record (%[SWE-176]). The class is the template's `class` option, and safety-criticality its `safety-critical` option, in `.skein/config.toml`; a change of class would be handled as %[SWE-021] says.

## Software and its class

| Software | Class | Reasons |
| --- | --- | --- |
| Skein: the `skein` program, its VS Code extension and its GitHub Action | C | A software development tool: it keeps, checks and renders the requirements, design, traceability, reviews and plans of other projects, from plain text in git. It flies on no vehicle, controls no equipment and carries no crew; no mission depends on it at run time. It is held to class C, the class of much of the mission support and engineering software it is meant for, by emanspeaks's decision (#379), so that it is a worked example of the template and a project that uses it as a tool (%[SWE-136]) can see how it is made. |

The documentation site (`site/`) and the tools of the repository (`tools/`) are part of the same project and held to the same plans; they ship in no release of the program.

## Safety-criticality

Recorded in the [safety-critical software determination](safety-criticality.md): Skein is not safety-critical. The `safety-critical` option is `false`.

## Concurrence

Classified by emanspeaks, the project's manager, on 2026-12-05 (#379). Skein has no software assurance organization independent of the project; the concurrence of assurance is the [assurance plan](sap.md)'s to record, and its absence is one of the project's departures from the NPR, recorded in its [Requirements Mapping Matrix](rmm.md).

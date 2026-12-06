+++
document = "SW-SCD"
revision = "A"
+++

# Safety-critical software determination

The determination of whether Skein is safety-critical (SWE-205; %[SA-205]), by the criteria of section 4.2 of NASA-STD-8739.8B. Skein is found not to be: nothing more is required of it for safety, and the template's `safety-critical` option is `false` in `.skein/config.toml`.

## Criteria

Software is safety-critical if it meets at least one of these (NASA-STD-8739.8B, section 4.2):

| Criterion | Met? | Basis |
| --- | --- | --- |
| a. Causes or contributes to a system hazardous condition/event | No | Skein is part of no system that has hazards: it runs on developers' computers, in CI and as a local or team web server, and its output is files and pages that people read. |
| b. Provides control or mitigation for a system hazardous condition/event | No | It controls nothing outside the files of a repository. |
| c. Controls safety-critical functions | No | It has no functions in any system's operation. |
| d. Mitigates damage if a hazardous condition/event occurs | No | As for b. |
| e. Detects, reports, and takes corrective action if the system reaches a potentially hazardous state | No | It monitors no system. |

## Determination

Skein, its VS Code extension and its GitHub Action are not safety-critical. No hazard analysis traces to them, so the project has no [hazards](hazards.md) with software in them and no [safety plan](safety-plan.md) beyond saying so.

A project with safety-critical software may still keep its records with Skein, and rely on what Skein reports (a trace, a count of coverage, an approval). Such a project uses Skein as a software tool and validates and accredits it for that use (%[SWE-136]); a defect of Skein's that hides a missing trace would reach that project's work only through its own review. The way Skein is made, and the records of this site, are there for that accreditation.

## Concurrence

Determined by emanspeaks on 2026-12-05 (#379). Skein has no safety and mission assurance organization; the determination is made again if Skein is ever given a part in a system's operation.

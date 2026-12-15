+++
document = "SW-DD"
revision = "A"
item = "PRD-13"
maturity = "B"
+++

# Software data dictionary

The data of Skein (handbook topic 5.07). Skein has no channels, sensors, telemetry, commands to equipment or processors to schedule: its data is the files it reads and writes, and the messages it exchanges with other programs. Each is defined, field by field, in the reference pages of this site, as an appendix of this dictionary.

## Files of a project

| Data | Defined in |
| --- | --- |
| `.skein/config.toml`: the project, its sources, citations, templates, repositories, forge, planning and maturity | [project files](../project-files.md) |
| `.skein/types/`, `.skein/links/`, `.skein/profiles/`: item types, link types, profiles | [project files](../project-files.md) |
| Items: markers in documents, item files with front matter, references, citations, `.skein-cites` | [writing items](../writing-items.md) |
| Review and approval records, and signers | [reviewing and approvals](../reviewing.md) |
| `.skein/network.toml`: the commits of other repositories | [other repositories](../repositories.md) |
| Results files: Skein's own, JUnit and TAP | [test results](../results.md) |
| Planning: work items, resources, calendars, overlays | [planning tutorial](../tutorial-planning.md), [project files](../project-files.md) |

## Exchanged with other programs

| Data | Defined in |
| --- | --- |
| Exports: the graph as JSON; items, links and citations as CSV; ReqIF 1.2; GitLab's requirements CSV; TaskJuggler | [commands](../commands.md), "export" |
| Imports: Doorstop, CSV, ReqIF, Jama Connect, GitLab's requirements, TaskJuggler | [importing](../importing.md) |
| The language server's requests and Skein's own | [VS Code](../vscode.md), and the requirements of the language server |
| The Model Context Protocol's tools | the requirements of `skein mcp` (`mcp.tools`) |
| The forges' APIs and Jama Connect's | [the forge](../forge.md) |

## Limits

No limit of rate or size is set on any of them; the same files give the same output, byte for byte (`principle.deterministic`).

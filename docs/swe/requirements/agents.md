# AI agents

What Skein gives the AI agents of its users, so that a coding agent in a repository with Skein documents knows how to read and write them, and can ask Skein rather than guess (emanspeaks, 2026-11-22, #180). The user documentation is in `docs/commands.md`.

## The Model Context Protocol server

%req[mcp.protocol]
`skein mcp` shall serve the Model Context Protocol on standard input and output, one JSON-RPC message a line, on the project in the directory it is started in (or `--root`): it answers `initialize` with the protocol version the client asks for when Skein knows it (else its newest), the tools capability, its name and version, and a few lines on what Skein is; `tools/list`, `tools/call` and `ping`; takes notifications in silence; and answers what it cannot read, and a method it does not know, with an error.

%req[mcp.tools]
The server's tools shall be Skein's commands, each with a description and a JSON Schema of its arguments, answering in JSON: `items` (the items, by type and by words in the ID or the text), `trace`, `check` (each problem with its file, line, column, severity, message and fix), `coverage`, `impact`, and the editing commands `new`, `link`, `move` and `result`. There is no `approve`: approvals are people's, never an agent's (%[agents.instructions]; #305, #356). A result recorded through `result` says it is an agent's: `by` is `agent for NAME` (or `agent`), whatever name it is given (#505). What a command refuses, and an argument that is missing, is an error result whose text says why.

## In VS Code

%req[vscode.mcp]
The VS Code extension shall offer `skein mcp`, run from the program it carries or the one `skein.path` names in the root of each project of the workspace, to VS Code's MCP support, so that VS Code's agents have Skein's tools with nothing to configure; in a trusted workspace only, and not when `skein.mcp.enabled` is off. (emanspeaks, 2026-11-22, #181.)

%req[vscode.chat-context]
The extension shall contribute a language model tool, `#skeinItem` in chat, that gives the trace of the item under the cursor, or of the item whose ID it is given, for an agent or a user to bring an item and everything linked to it into a chat.

%req[vscode.agent-instructions]
The command **Skein: Write Agent Instructions** shall run `skein agents` in the root of the current project (%[vscode.projects]), with the file `skein.agents.file` names and as a skill file when `skein.agents.skill` is on, and say what it wrote.

## Agent instructions

%req[agents.todo]
`skein agents` shall add to what it writes, and `skein init` shall end with, what is still to do in setting up the project: template options not given, no citation sets, no `[maturity] milestone` where the project has maturities, templates brought along whose documents are not written, documents still the template's skeletons (up to six named), and no CI job of the forges' that runs Skein; nothing when it is all done. (Issue #265.)

%req[agents.instructions]
`skein agents` shall write what a coding agent should know of the project's Skein documents into its agent instructions file (`AGENTS.md`, or `CLAUDE.md` where there is one and no `AGENTS.md`, or the file `--file` names): what Skein is, how markers, parts and references are written, the commands that edit items, the project's sources, item types (with their categories, statuses and attributes), link types and citations, where its work is planned (the plan's TaskJuggler file and the commands that change it, or the work items' attributes, which `skein migrate plan` would move, the owner's to decide; #479), to run `skein check` after editing, and that approvals and reviews are people's, never an agent's (no `skein approve`, `review` or `clear`, no edits to their records, the signers or the baselines). The section is between two markers, so that it is written again in place, and the rest of the file and its line ends are kept. With `--skill`, it writes the same as a skill file (`.claude/skills/skein/SKILL.md`). `skein init` writes the section too.

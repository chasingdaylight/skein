# Changelog

## 0.3.0 (unreleased)

- The program it carries is skein 0.3.0: scheduling by people's availability, limits and alternatives, costs and accounts (`skein cost`), TaskJuggler import and export, and GitLab fixes; the release notes on GitHub list them.
- **Show Plan** places work where its people have time, as `skein schedule` now does (#378; `skein level` is gone), and a bar's tooltip gives the work's cost where the project keeps rates (#388).
- **Show Graph** keeps its filters between sessions, also after VS Code restarts (#355).
- **TaskJuggler files** (`.tjp`, `.tji`), the plan's language, are colored, with comments, brackets and indentation as the language has them, and their tasks, resources and accounts are in the Outline view and the breadcrumbs, with Go to Definition, Find All References and hover on their IDs, macros and includes, completion of keywords, IDs and macros, and Rename Symbol across the plan's files; lenses go from a work item to its task and back, and the hover on a task shows its work item and scheduled days; a problem in a macro's text is marked at the call, naming the macro (#480).
- Show Plan's drags and the item form write a task of the plan into its TaskJuggler file: its `start`, `length` or `duration`, `Status` and links (#480).
- **New Item** and **Edit Item** refuse to write into a file with unsaved changes, and say to save it first, rather than lose them.

## 0.2.2

- The program it carries is skein 0.2.2; nothing else changed in the extension.

## 0.2.1

- A release, no longer a pre-release or a preview: the Marketplace and Open VSX offer it to everyone (emanspeaks, 2026-11-27).
- In a workspace of several folders, or with a project inside a folder rather than at its top, the extension starts and serves every project: each file from its own project (the Markdown preview, the problems, hover and the rest), and the views from the project of the active editor; **Skein: Choose Project...** picks another (#307).
- The features are easier to find (#308): the Items view is in a Skein view of the activity bar of its own, with **Go to Item** on its title bar and a note on what to do while it is empty; a **Skein** menu on the title bar of a Markdown editor (New Item in This Document, Edit Item, Trace, Go to Item, Coverage, Plan, Graph); the status bar's coverage opens a list of all of Skein's commands; **Skein: Initialize a Project...** runs `skein init` with a template chosen from a list; and **Skein: Get Started** is a walkthrough.
- **New Item in This Document** starts on the type of the items already in the document, and the ID field of a type that is not numbered no longer suggests `lex.comment.line` (#310).

## 0.2.0

- The `skein` program in the Windows and macOS packages is signed: `skein.exe` with an Authenticode signature, the macOS `skein` with a Developer ID and notarized by Apple.

## 0.1.1

- The extension carries the `skein` program for its platform and puts it on the `PATH` of new terminals, so `skein check` works there with nothing else installed. There is a package for Windows, Linux, Alpine and macOS, each for x86_64 and arm64; other platforms get the package without a program.
- The setting `skein.path` names another `skein` to use, and the command "skein: Show Version" says which one is in use.
- The extension has an icon: the skein logo.
- The extension starts skein's language server (`skein lsp`) in a skein project: the problems of `skein check` in the Problems panel, with quick fixes; go to definition, references, hover, completion and rename of IDs; and code lenses above items with their links and **Trace**.
- **skein Items**, a tree in the Explorer of the items by source and file; the **Trace** and **Coverage** views, in the colors of the theme; the coverage in the status bar.
- **Plan**: a Gantt chart and a board of the work items, whose bars and cards are dragged to change an item's dates or status, written into its file.
- For VS Code's AI agents: `skein mcp` offered to VS Code's MCP support, the chat tool `#skeinItem`, and **Write Agent Instructions**; settings `skein.mcp.enabled`, `skein.agents.file`, `skein.agents.skill`.
- **New Item** and **Edit Item**: a form of an item's category, status, attributes and links, written into its file.
- **Graph**: the network of items and links, with search, filters, an item's trace beside it and the actions on items.
- VS Code's Markdown preview shows a saved document as `skein render` writes it.
- Highlighting, tuned on a real specification in the built-in themes: the marker of a tested example on its fence's line is highlighted; a marker only at the start of a line, a list entry or a quote, where Skein reads one; an item's ID in a color of its own (`entity.name.function.item-id.skein`, which was `entity.name.tag.item-id.skein`), apart from the item type's.
- Commands **Trace**, **Show Coverage**, **Show Plan**, **Go to Item...**, **Refresh Items** and **Restart the Language Server**; settings `skein.codeLens.enabled`, `skein.statusBar.coverage` and `skein.trace.server`.

## 0.1.0

- Highlighting of skein's item markers (`%type[id words key=value]`) and references (`%[id]`, `%[id words]`) in Markdown files.

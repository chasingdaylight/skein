+++
document = "SW-SDD"
revision = "A"
item = "PRD-14"
maturity = "B"
+++

# Skein: design

Status: draft for acceptance by emanspeaks. Merging the pull request that adds this document accepts it; later changes go through pull requests that change it.

## 1. Purpose

Skein manages the items that describe a project (needs, requirements, decisions, specification rules, design elements, tests) as plain text in git, with stable IDs and typed links, and turns them into checked, traceable, readable documents.

It exists because the free options each give up something essential:

- **Doorstop** keeps items as files in git but stores one item per file, which fragments prose, and is a Python tool with a thin view of the graph.
- **sphinx-needs** has the richest model (typed items, filters, matrices) but ties a project to Python, Sphinx and directive-heavy sources.
- **StrictDoc and OpenFastTrace** are requirements-shaped: good for "the system shall" lists, awkward for a specification written as connected prose.
- **Hosted tools** (OpenProject, GitLab requirements, DOORS) are interactive but keep the truth in a database, not in the repository.

Skein takes the parts that work: Doorstop's files in git and its suspect links; sphinx-needs's typed items, filters and matrices; the Ferrocene Language Specification's atomic paragraphs with IDs and checksums; the Rust Reference's test annotations; StrictDoc's source-code markers and editing interface; OpenFastTrace's coverage across many levels.

### Non-goals

- **Not a forge.** Discussion, code review and merging stay in the forge's issues and pull or merge requests. Skein does plan the work (section 10), keeping the plan in git the way it keeps everything else.
- **Not a general static site generator.** Skein renders its own documents and views (section 8); it is not a tool for building arbitrary websites.
- **Not a database.** Any index or cache Skein builds is derived from the files and can be deleted.
- **Not access control.** Who may read or change what is the repository's and the forge's business; Skein cannot restrict parts of a repository. Material that must be restricted (export-controlled, proprietary) goes in a repository of its own, linked as section 10.5 describes.

## 2. Principles

1. **Plain text in git is the source of truth, with no database.** Every item, link, review, baseline, schedule, date, estimate and allocation Skein holds is in files under version control, so it can be edited offline, with any editor or tool, and reviewed and merged like code. What a forge already holds (an issue's state, assignees, labels) stays sourced there and is not duplicated (section 10.4). Everything else is generated.
2. **Forge-neutral.** Skein works with nothing but a git repository. Integrations with GitHub, GitLab and Forgejo are adapters; the core never relies on a feature one of the three lacks (section 7).
3. **Schema-driven.** A project declares its item types, their attributes, the links allowed between them and the rules they must satisfy. Skein has no built-in notion of "requirement" or "test".
4. **Prose-friendly.** An item can be a file of its own or a paragraph inside a document, so a specification reads as a document while every paragraph stays an item.
5. **Cheap for people and agents.** Small text files, readable IDs, one obvious place for everything; no generated file is ever edited by hand.
6. **Deterministic.** The same inputs (the files, and the forge data where it is used) give byte-identical outputs, so generated files diff cleanly and CI can check them.
7. **One binary, one codebase.** Zig, built with the latest official release at the time of each Skein release (0.17.1 now), pinned per release (emanspeaks, 2026-11-21); no runtime dependencies, on Windows, Linux and macOS; the documentation site is a package of its own with Zine as its one fetched dependency, so that Skein itself fetches nothing (emanspeaks, 2026-11-27, #322). Skein must be usable where outside dependencies need special approval, because a dependency that is downloaded and updated over the years is a supply-chain risk (emanspeaks, 2026-11-21). So nothing is fetched at build time or run time, and nothing is run as a separate tool: what Skein takes from other projects is copied into its repository as a fork that Skein maintains. Each piece is read before it goes in, recorded with its origin (project, commit) and license, and updated only on purpose, by a reviewed change.

## 3. Concepts

- **Project:** a git repository with a `.skein/` directory at its root. A project can span several repositories, one of which holds what they share (section 10.5).
- **Schema:** the project's item types, attributes, link types and rules.
- **Item type:** a kind of item, for example `need`, `srs`, `design`, `test` for a requirements set, or `proposal`, `rule`, `test` for a language specification. A type declares its ID pattern, its attributes, which links it may or must have, and its categories if any (for a specification's rules: syntax, legality, dynamic semantics, implementation-defined, undefined, informative).
- **Item:** one identified piece of text with a type, attributes and links. Its **fingerprint** is a hash of its normative content (text and attributes the schema marks as normative), used to detect change. The content is normalized first (line endings, runs of white space, wrapping), so reformatting a file changes no fingerprint.
- **Status:** every item has one, from a lifecycle the schema declares (for example draft, approved, deprecated, removed). A removed item leaves a tombstone, so its ID is never used again and old citations of it can be explained.
- **Link:** a typed, directed reference from one item to another (`derives-from`, `implements`, `verifies`, `introduced-by`, ...). Skein records the fingerprint of its target when it was last reviewed (section 6); when the target changes, the link becomes **suspect** until someone reviews it again.
- **Document:** an ordered, readable assembly of items and narrative text (a specification chapter, an SRS, a design description). Narrative text is not an item and carries no obligations.
- **Citation:** a reference to an item from outside the item files: a test that says which rules it checks, a source file that says which requirement it implements, a commit or pull request that names an item.
- **Result:** the outcome of a test for an implementation, imported from a test run, attached to the items the test cites.
- **Verification record:** evidence that an item is satisfied by a method other than an automated test (analysis, inspection, demonstration, a manual test procedure that was run): who, when, of which version, with what outcome, and where the evidence is.
- **Approval:** a record in git that a named person approved an item at a given fingerprint (section 6).
- **Profile:** a named selection of items (for example one stage of a language that is defined in stages, or a software class of NPR 7150.2D), for which documents, coverage and compliance can be produced separately.
- **Baseline:** a named, immutable state of the item graph, against which changes and coverage are compared: a git tag (section 6).

## 4. Sources

### 4.1 Configuration and schema

A `.skein/` directory at the repository root holds Skein's own files (emanspeaks, 2026-11-21): the configuration (item directories and documents, the schema, citation patterns, outputs, the forge and the other repositories of the project), and the data that belongs to no item file and that the forge does not hold, such as reviews of links, resources and calendars, time logs, schedules and the planning data the forge cannot store for an issue, and planning overlays (section 10.4). Items and documents themselves live wherever the project wants them (`docs/`, `spec/`, beside the code); `.skein/` is for Skein's bookkeeping. Its files and the front matter of items are TOML (emanspeaks, 2026-11-21): simple enough for Skein to parse with its own code, with real date and time types for schedules, and readable by other tools. Deep nesting, where TOML is awkward, is avoided by keeping one thing per file (one person, one item type, one mirrored issue).

### 4.2 Item files

An item of its own is a Markdown file with a front-matter block (ID, type, attributes, links) and a body. This is close to Doorstop's Markdown items, so Doorstop trees can be converted mechanically (section 11).

### 4.3 Paragraph items in documents

In a document, any paragraph or list item can be an item by carrying a marker with its ID and, where the type has categories, its category. Links and attributes go in a compact form after the marker or in a short block below the paragraph. The marker comes first, at the start of the paragraph or list item or on a line of its own before it (emanspeaks, 2026-11-21), in the manner of the Rust Reference (`r[lex.comment.line]`): with one line per paragraph, a marker at the end of the line would be out of sight. It is spelled `%type[id words]`, where a bare word is the category or the status; the percent sign makes it stand out and keeps prose such as `array[i]` from being one. It is plain text, cheap to type, readable in a raw view on any forge, and easy to find with grep. A list entry with a marker, in a list that belongs to an item, is a part of that item. A part is an item in its own right, and its ID may extend the ID of the containing item (`%rule[.as]` in `lex.keywords` is `lex.keywords.as`). The content of the containing item includes the content of its parts: its fingerprint covers the name and fingerprint of each part, like a tree in git (section 6), and for coverage it counts as covered when it is covered itself or when all its parts are. IDs are readable and hierarchical (`lex.comment.line`, `expr.as.narrow`), as in the Rust Reference, or numbered (`SRS-012`), as Doorstop's are; the scheme is chosen per item type in the schema (emanspeaks, 2026-11-21). They are never random.

### 4.4 Citations in code and tests

Comments in source and test files cite items, with a configurable pattern per file type (for example `// spec: expr.as.narrow` in a conformance test, `/// Implements SRS-012.` in a Zig doc comment). A directory can carry a file that cites items for every test inside it. Skein checks that every citation names an existing item of an allowed type.

Later: code examples inside documents can be marked as tested, and `skein` extracts them for the project's own test driver, so the examples in a specification cannot go stale.

### 4.5 Results and verification records

Skein imports test results in common formats (JUnit XML, TAP, and a small native JSON format for test drivers that write their own), records which implementation and version produced them, and attaches them to the items the tests cite.

Not everything is verified by an automated test. The schema can give an item a verification method (test, analysis, inspection, demonstration), and a verification record, a small file written by hand or through the VS Code extension, supplies the evidence for the other methods and for manual test procedures. `coverage` counts an item as verified by whichever its method requires.

### 4.6 References in prose

Text refers to items inline: a rule cites another rule, a sentence uses a defined term, a requirement points at a design element. An inline reference is a marker without a type (emanspeaks, 2026-11-21): `%[id]`, or `%[id words]` to show the words in place of the ID. It leaves the double brackets of wikis and site generators to those tools. `check` verifies every one, the renderer turns them into links and builds each item's "referenced by" list, and renaming an ID updates them. Defined terms are items of a type the schema declares, so a glossary is a filtered list.

### 4.7 External standards

A standard the project must comply with (NPR 7150.2D's requirements, a coding standard, a customer's specification) is an item set of its own: read-only, kept in its own repository or directory, imported once from its source (CSV to begin with) and versioned. Project items link to its items, so a compliance matrix is an ordinary trace view. Applicability is by profile (a software class), and tailoring, waivers and deviations are item types the schema declares, linked to the requirement they relax, with their rationale and approval.

## 5. The engine

A command-line tool, `skein`, with subcommands that each do one thing and fail with clear messages and a nonzero exit status:

| Command | Does |
| --- | --- |
| `check` | Validates the configuration, the schema, every item and link, every citation; reports duplicate, unknown and malformed IDs, missing required links, suspect links. The command CI runs. |
| `trace <id>` | Shows an item with everything above and below it, as text or JSON. |
| `coverage` | Reports, per item type and per category, which items lack the links or citations the schema expects (for example rules without tests), and the results per implementation. |
| `review <id>` / `clear <id>` | Records that an item, or the links to a changed parent, have been reviewed, by updating the stored fingerprints. |
| `approve <id>` | Records an approval of an item at its current fingerprint (section 6). |
| `diff <ref> [<ref>]` / `impact` | Shows which items were added, changed or removed between two commits or baselines, and what a change reaches: the items downstream, the links it makes suspect, the tests to run again. Text, JSON, or a summary for a pull request. |
| `baseline <name>` | Freezes a baseline: writes what a tag alone would not hold, commits and tags (section 6). |
| `new` / `move` / `link` | Creates items with the next free ID, renames IDs (keeping an alias), adds links; keeps files consistent so no one edits fingerprints by hand. |
| `apply` | Writes a planning overlay's values to the forge and removes them from `.skein/` (section 10.4). |
| `mirror` / `sync` / `publish` | Copies the forge's data into a full plain-text mirror, writes offline edits back to the forge, and re-creates mirrored data on another forge (section 10.4). |
| `import` | Converts Doorstop trees; imports items from CSV (requirements from a spreadsheet or a DOORS export, an external standard); imports test results. |
| `export` | Writes the whole graph as JSON (for other tools and agents) and any matrix or list as CSV, and ReqIF for interchange with DOORS and similar tools. |
| `render` | Builds the site, and each document as a single file for delivery (section 8). |
| `lsp` | The language server (section 9). |
| `serve` | The site, live from a checkout, and editing it in a browser, on one's own computer or for a team (section 9). |
| `api` | One of `skein serve`'s editing requests: how the static site's edit mode asks skein built for WebAssembly (section 9.1). |
| `jama` / `gitlab-requirements` | Keep Jama Connect's items, or GitLab's requirements, to the items (section 9.5). |

The graph is built from the files on every run; for large projects a cache under the build directory may speed it up, but deleting it changes nothing.

## 6. Change, review and baselines

- Every item has a fingerprint over its normative content. For each link, Skein records the fingerprint of the target as last reviewed; a changed target makes the link suspect, and `check` reports it until `clear` records the review.
- Review records are kept in `.skein/`, never in the items or beside the documents (emanspeaks, 2026-11-21), so sources hold no hashes and document folders hold no extra files. Under `.skein/reviews/` there is one file per document or item directory, with one sorted line per link, so two branches conflict only where both reviewed the same document. Skein writes these files; no one edits them by hand.
- **Baselines are git tags**; `check`, `coverage` and `diff` can compare against one ("what changed since v0.3", "which rules are new and untested"). A tag freezes everything that is in git. The only thing it does not freeze is a value the forge holds (an issue's due date or milestone), so where a plan uses such values, `skein baseline` first writes them to a file under `.skein/baselines/`, commits it, and tags that commit. A project with no forge data in its plan just tags.
- **Approvals are in git** (emanspeaks, 2026-11-21), and can be required in roles, in order, and signed (section 9.4): who approved which item, when, and at which fingerprint, under `.skein/` like the review records. `skein approve` writes one; the forge adapter can also write them from a merged pull request's approvals, so the forge's review is the act and git keeps the record. They survive a move to another forge and can be shown to an auditor. An item whose content changed after its approval is reported as no longer approved, and the schema can require approval for a status (no `approved` requirement without one).
- **IDs are never reused.** `check` reports an ID that a tombstone holds, and two branches that took the same new number are caught when they meet, with `skein move` to renumber one.
- **History as data:** counts over time (items by status, changes per baseline, coverage) come from git history the same way burndown does (section 10.3), for the measurement reports that standards such as NPR 7150.2D ask for: the generated request `history`.

## 7. Forges

The core needs only git. Everything that involves a forge goes through an adapter with one small interface, implemented for GitHub first, then GitLab and Forgejo:

- Resolve an item's links to issues and pull or merge requests (references written in item attributes or commit messages).
- Read the reviews and approvals of a merged change, to record them in git (section 6).
- Read and write the planning fields its forge stores (section 10.4).
- Report `check` and `coverage` results in CI in the forge's format (annotations, summaries).

Forge data is read live (emanspeaks, 2026-11-21): views and checks that use it follow the forge as it changes, and without a connection they use the last values read, or the mirror, and say so. Skein's output is still determined by its inputs: the same files and the same forge data give the same bytes.

A capability that only one forge has (for example GitHub Projects fields or issue types) may be used by that adapter for convenience, but Skein's own features never depend on it. Acceptance of a proposal or a design change is a merge, which all three forges have.

## 8. Rendering

`skein render` builds the site itself: documents with every item anchored by its ID, generated matrices, coverage pages, per-item backlinks, filtered lists, schedules and charts, as static HTML that needs no server. Rendering is part of the one codebase (principle 7), not a separate tool (emanspeaks, 2026-11-21).

- **The renderer is forked from Zine** (MIT) and merged in (emanspeaks, 2026-11-21), copied in piece by piece as Skein needs it rather than all at once. Zine 0.14.1 builds on about a dozen other projects (SuperMD, SuperHTML, Ziggy and Scripty by the same author; a C Markdown parser, cmark-gfm; an image library, a syntax highlighter, a time library and more), and Skein expects to take most of them in time, each under the rule of principle 7.
- **The Markdown parser** is the first piece, since Skein must parse Markdown in any case to find paragraph items. cmark-gfm can stay as C code that Zig compiles, be converted to Zig, or be replaced by a parser of Skein's own; all three are acceptable, and the choice is made when that code is written.
- The output is plain HTML and CSS; `skein render` can also write plain Markdown pages for another site generator.
- Search, backlinks and a broken-reference check are Skein's own, built from the graph.
- **Documents for delivery:** each document can also be rendered as one self-contained HTML file with a print style sheet (title page, numbered sections, page headers, a change record from the baselines), which any browser prints to PDF. Projects that hand over documents, as NPR 7150.2D work does, need this more than a site.
- **Profiles and editions:** a document or the whole site can be rendered for one profile (only what applies to one stage, or to one software class), and for several baselines side by side (`render --editions`), so readers can pick the edition that matches a release.
- **Charts and diagrams that Skein computes** (trace graphs, Gantt charts, burndown and burnup, resource load) are drawn by Skein itself as static SVG, so they are deterministic, diff cleanly, and need no JavaScript or outside tool.
- **Mermaid** blocks written by hand in documents (flowcharts, sequence and state diagrams) are kept as they are. VS Code and all three forges draw them in their own Markdown views; on the rendered site they are drawn by a copy of mermaid.js that is vendored in Skein's repository and shipped with the site (emanspeaks, 2026-11-21), never loaded from a content delivery network, and updated when Skein chooses. Mermaid's own command-line renderer is not used, since it needs Node.js and a headless browser. Skein can also export its own graphs as Mermaid source, for pasting into issues and pull requests, which all three forges render.

## 9. Interactivity

1. **A language server** (`skein lsp`) for the item and document sources in any editor: go to definition on an ID, find references, completion of IDs and link targets, hover previews, diagnostics from `check`, rename of an ID across files.
2. **A VS Code extension** on top of it is Skein's graphical interface (emanspeaks, 2026-11-21): the item tree, trace views, coverage, forms for items, and the interactive planning views (section 10), where dragging a bar in the Gantt chart or a card on a board writes the change to the item's file. The extension is thin, as a language-server extension should be: its TypeScript only connects VS Code to the `skein` binary, which holds the logic and draws the views, so other editors can use the same server. The packages an extension must take from npm are the one outside dependency that cannot be avoided for now; keeping the TypeScript to that connection keeps them to the minimum.
3. **A web interface on the same files, in two steps** (#105; emanspeaks, 2026-11-27), for everyone: reviewers, managers and authors. First `skein serve`, in the skein binary, which serves the rendered site from a checkout and edits its files (on this computer, then for a team on a shared server, with no forge needed). Then an edit mode on the static site, with skein built for WebAssembly checking the edits in the browser and the forge's API saving them, so the hosted pages stay static files that any web server, or a file share, can serve. A save reaches git as the project chooses: a pull request (the default where there is a forge), a branch merged in the interface (the default where there is none), or a commit with the items approved after; Skein warns where the chosen way was not followed, and does not block it (#280).

### 9.1 Where an edit is made, and how it is checked

Every way of editing runs the same code: the language server, `skein serve` and the static site's edit mode all read the project with `Workspace.open`, write with the same form code (`edit/form.zig`, `edit/item_form.zig`), and check with `skein check`'s own checks, the text as typed given in place of the file on disk (`cli.Common.unsaved`). Only where the code runs differs.

| Where | What runs `check` | What a save writes | Who |
| --- | --- | --- | --- |
| VS Code | `skein lsp`, on the computer | the file, as the editor saves it | the computer's user |
| `skein serve`, on one computer | the server | the checkout, or the person's change's worktree | git's user |
| `skein serve`, for a team | the server | the person's change's worktree | the person signed in |
| The static site | skein built for WebAssembly, in the page | the browser's storage, then the forge's API | the token's owner |

An edit in `skein serve`'s pages, from the form to the file:

```mermaid
sequenceDiagram
    actor P as Person
    participant B as Page (edit.js)
    participant S as skein serve
    participant F as Files (checkout or worktree)
    P->>B: opens an item's form
    B->>S: GET /_skein/form?id=ID
    S->>F: reads the project
    S-->>B: the type's fields, the item's values, a hash of its file
    loop as the person types
        B->>S: POST /_skein/preview (the values)
        S->>S: the file as the form would write it, checked, not saved
        S-->>B: the problems of that file, and how many elsewhere
    end
    P->>B: Save
    B->>S: POST /_skein/save (the values, the hash)
    S->>F: the file's hash now
    alt the file changed since the form read it
        S-->>B: refused, nothing written
    else unchanged
        S->>F: writes the marker or front matter
        S->>F: commits, as the project saves (9.2)
        S-->>B: saved
        B->>S: GET /_skein/stamp, every second
        S-->>B: the files changed: the page loads again
    end
```

The static site asks the same requests of skein in the page:

```mermaid
sequenceDiagram
    actor P as Person
    participant B as Page (edit.js, static.js)
    participant W as skein.wasm (wasi.js)
    participant L as Browser storage
    participant G as Forge API
    B->>B: loads skein.wasm and files.json, applies what L keeps
    P->>B: edits, saves
    B->>W: skein api POST save (the files in memory)
    W-->>B: written, in memory
    B->>L: the changed files
    P->>B: Propose them on the forge
    B->>P: asks a token (once a session)
    B->>G: a branch edit/NAME, one commit, a pull request
    G-->>B: the pull request's address
    B->>L: forgets the changes
```

### 9.2 How a save reaches git

`[serve] save` decides (#280; emanspeaks, 2026-11-27). A checkout cannot enforce it, so `skein check` warns where it was not followed, from the commit that set it, and refuses nothing.

```mermaid
flowchart TD
    save[A save in skein serve] --> mode{"[serve] save"}
    mode -->|commit| commit[A commit on the branch, as the person]
    commit --> push1[Pushed when the branch has an upstream]
    mode -->|branch or pull-request| open{A change open?}
    open -->|no| start[Start one: a branch edit/NAME in a worktree of its own]
    start --> into
    open -->|yes| into[A commit in the change's worktree]
    into --> done{When the change is done}
    done -->|branch| merge[Merge into the branch, in the serving checkout] --> push2[Pushed when the branch has an upstream]
    done -->|pull-request| propose[Push edit/NAME, open a pull request] --> review[Reviewed and merged on the forge]
    review --> record[skein approve --from-pull-request in CI]
```

The default is `pull-request` where the project names its forge and `branch` where it does not; `commit` is never the default. Each change has a worktree of its own under the git directory, so several people edit at once and the serving checkout stays on the branch changes go to.

### 9.3 Signing in

Reading needs nobody to sign in; changing or approving anything does (emanspeaks, 2026-11-27).

```mermaid
sequenceDiagram
    actor P as Person
    participant B as Browser
    participant X as Reverse proxy
    participant S as skein serve
    participant I as Forge or OIDC provider
    alt --sign-in proxy
        P->>X: signs in to the organization (the proxy's job)
        X->>S: each request, with X-Forwarded-User and X-Forwarded-Email
        S->>S: believed only from the proxy's addresses (--proxy)
    else --sign-in forge or oidc
        B->>S: GET /_skein/sign-in?back=PAGE
        S-->>B: to the provider's authorize page, with a state
        B->>I: signs in
        I-->>B: back to /_skein/oauth with a code
        B->>S: the code and the state
        S->>I: the code, with the app's secret
        I-->>S: a token, and with OIDC an ID token (who, and when)
        S-->>B: a session cookie (HttpOnly), back to PAGE
    end
```

### 9.4 Approvals

An approval is a record in git, `.skein/approvals/`, of who approved an item's content (its fingerprint), when, and in which role. A change to the item leaves the record and makes the item no longer approved. How the record is made, and what makes it count where a type asks for a signature (`[approval] signed`, for every role or some; #287, #288):

```mermaid
flowchart LR
    subgraph given[Given]
        local[skein approve --sign, on one's own computer]
        serve[Approve in skein serve, signed in]
        pr[A review on the forge, then approve --from-pull-request in CI]
    end
    local --> key[The commit signed with the approver's key: OpenPGP, SSH, or a badge's X.509 certificate]
    serve --> trail[The record keeps the sign-in: provider, subject, when, whether again]
    pr --> link[The record keeps the pull request's address, and whether the forge asked for a sign-in again]
    trail --> server[The commit signed by the server's key]
    link --> server
    key --> check{skein check}
    server --> check
    check -->|the approver's key, in signers.toml| ok[Counts as signed]
    check -->|a server's key, in signers.toml servers| electronic[Counts as an electronic signature]
    electronic -->|"approve_sign_in = again"| again[Only if signed in again, or the forge asked]
```

With `[approval] in_order = true` the roles are levels: an approval counts only once each role before it has approved the same content. A schedule change approved by PP&C needs no signature, and the project manager's approval after it does:

```mermaid
sequenceDiagram
    actor C as PP&C
    actor M as Project manager
    participant S as skein serve
    participant I as OIDC provider
    participant G as git
    C->>S: Approve, as ppc
    S->>G: the record, with the session's sign-in (no signature asked of ppc)
    M->>S: Approve, as project-manager
    S-->>M: must be signed: sign in again
    M->>I: signs in again (prompt=login)
    I-->>S: an ID token whose auth_time is now
    M->>S: Approve, as project-manager
    S->>G: the record, signed_in again = true, committed and signed by the server's key
    Note over S,G: skein check: project-manager after ppc, its e-signature from a listed server
```

### 9.5 Other tools

Git stays the truth; other tools are kept to the items, and what changed there is reported, never taken in silently.

```mermaid
flowchart LR
    skein[Items in git] -->|skein jama: create, update, relate| jama[Jama Connect]
    jama -->|skein import jama: once, to begin| skein
    skein -->|skein gitlab-requirements| gl[GitLab requirements]
    skein -->|export reqif| doors[DOORS and others]
    doors -->|import reqif, csv| skein
    jama -.->|changed or removed there: reported| skein
```

## 10. Planning

Skein plans and tracks the work as well as describing the product, taking from OpenProject the parts that matter: work packages with dates and dependencies, Gantt charts, boards, burndown, resource management, and comparing a plan with a baseline. The difference from OpenProject is the same as everywhere else in Skein: the plan is files in git, not a database.

### 10.1 Work items

- **Work is the plan's tasks**, written in TaskJuggler's language (section 10.6): `plan.tjp` at the project's root and the `.tji` files it includes, macros and all. Each task is a work item. Its schedule details (effort, length or duration, dependencies with their gaps, allocations, priority, limits, fixed dates, the direction it is scheduled in) are written in the task and nowhere else (emanspeaks, 2026-12-06, #457: option B).
- **IDs.** A task carries its Skein ID in an attribute of its own, `Skein`; its TaskJuggler ID is that ID rewritten to TaskJuggler's rules for IDs (letters, digits and `_`, dotted by parent), as `skein export tjp` writes it. A task written by hand, with no `Skein`, has its full TaskJuggler ID as its Skein ID (#473). `[schedule] file` in the configuration names the plan; `src/graph/tasks.zig` reads it after the sources and joins each task to its Markdown half, and `src/planning/from_plan.zig` gives the scheduler the task's values in place of the item's attributes.
- **The Markdown half.** An item of the same ID in a document may hold what is not schedule: the work's text, its links to the product items it serves (`implements` a requirement, `verifies` a rule), its status, its reviews and approvals. It holds no schedule attribute, so nothing is written twice and nothing needs checking for agreement. Its fingerprint is the Markdown half's, so a change of schedule does not make an approved work item suspect.
- **What makes work an item rides in the task** as data attributes declared with `extend` (a link type's targets, the status, the forge's issue, and the item type where a project has several types of work: `Delivers "REQ-003"` for the link type `delivers`, `Status`, `Issue`, `Type`), which TaskJuggler reads and never schedules with. So a Gantt bar traces to the requirements behind it, and a requirement's coverage shows the work still open on it, whichever half says so.
- **Milestones** are TaskJuggler's: a task marked `milestone`. Its scope, for burn charts, boards and `check`, is everything it depends on, directly or through other tasks, stopping at another milestone, whose work is its own; a container brings in its children (emanspeaks, 2026-12-07, #473).
- **Scheduling.** Skein computes the schedule, the slack and the critical path (section 10.6), and `check` reports what cannot be met: a fixed date before a predecessor's end, a child outside its parent, a milestone the plan misses, work that does not get the time it needs, and what TaskJuggler reports after scheduling (`minstart`, `maxend` and the rest; #477).
- **Time spent** is TaskJuggler's bookings: `skein time` writes a `booking` into the plan's bookings file (`.skein/bookings.tji`), and the scheduler takes it as work that has happened (#476, #478).
- **Before the migration.** Work items written as items of a type with a `[planning]` table (markers with `start=`, `estimate=` and the rest), with `.skein/resources.toml`, are how Skein planned before; they are read as before until `skein migrate plan` moves them to a plan (#479), and `check` then warns of schedule attributes left in items. The migration writes the plan as `skein export tjp` does, with the hours logged before the plan's day as bookings, and is shown before it is done (`--write`).

### 10.2 Resources

- **Resources are TaskJuggler's:** `resource` with its nested groups (Skein's teams), `workinghours`, `vacation` and `leaves`, `shifts`, `limits`, `efficiency` and `rate`, and the project's own working hours and holidays. They are kept in `.skein/resources.tji` by default, or in the plan's one `.tjp` file when a project keeps everything there (emanspeaks, 2026-12-06, #473). `.skein/resources.toml` goes; `skein migrate plan` moves it (#479).
- The schedule books each resource's slots to the work they are allocated (section 10.6), so nobody is planned for more than they can work. Skein shows each person's booked hours per week next to what they can work, and `check` reports the work that could not get its time.
- People are known by the ID the plan gives them; the user name on the forge is an `extend` attribute of the resource, `Login`, and Skein names the person by it where it is given (in assignees, the time log and the views), so the forge's assignees compare with the plan's (#473). A project of several repositories keeps its resources once, in its planning repository (section 10.5).

### 10.3 Views

- **Gantt chart:** bars, milestones, dependencies and the critical path, by version, by person, or for any filter; with a baseline's bars beside the current ones to show slippage.
- **Burndown and burnup** per milestone, version or iteration, modeled on GitLab's charts (emanspeaks, 2026-11-21), which GitLab offers only in its paid tiers. Over the milestone's dates, day by day: the burndown shows what remains, against a straight guideline from the starting total to zero; the burnup shows the total scope and what is completed, so work added or removed during the milestone is visible instead of looking like lost progress. Both count either items or weight (effort). They are built from events, as GitLab's are: an item added to or removed from the milestone, closed or reopened, its weight changed. Events come from where each value lives: the forge's issue events for what the forge holds, and git history on the main branch for what Skein holds; so nothing records snapshots by hand and a chart can be rebuilt for any past milestone.
- **Boards** by status, assignee or version, and a **roadmap** of versions with what each contains and how far along it is.
- **Resource load** per person and week, as a table and a chart.
- **Times of day** are shown only where work starts or ends inside a day; elsewhere, dates (#472).
- The same filters as everywhere else ("open tasks implementing chapter 4", "work on rules with no test"), as pages and in `skein export`.

### 10.4 Forge issues

Discussion stays in the forge, so a work item can be linked to an issue, and an issue can be a work item of its own without a separate file. Skein wraps the forge's data instead of copying it (emanspeaks, 2026-11-21):

- **The forge is the truth for what it holds.** What it holds depends on the forge: GitHub, GitLab and Forgejo differ in milestones, due dates, weights, dependencies, time tracking and custom fields. Each adapter declares which planning fields its forge stores, and Skein reads those through it.
- **`.skein/` holds only what the forge lacks:** schedules, allocations, lags, capacity, links to milestones or work outside git, and whatever field the chosen forge cannot store. It is keyed by the issue's reference and never repeats a value the forge holds, so with a richer forge `.skein/` holds less. Moving to another forge moves a field between the two sides; `skein` writes the fields the new forge lacks into `.skein/` as part of the move.
- **No mirror by default.** Values read from the forge are cached under the build directory, derived and deletable, so the last view of them is available offline; nothing of them is committed except as below, or when a full mirror is chosen. Charts that need the history of forge-held fields (a burndown of closed issues) read it from the forge's issue events, which all three forges keep.
- **The plan's tasks carry the forge's fields** where the plan holds them: `skein apply` and the other commands that write the plan write them into the task (#478).
- **Baselines** are the exception: `skein baseline` writes the forge-held values a plan uses (for example due dates, at the moment a version's plan is frozen) into git before tagging (section 6), a deliberate, named snapshot rather than a running copy.

#### Overlays and what-if plans

A branch of the plan can explore a different schedule: other priorities, assignments, dependencies or dates. Changes to what Skein holds are ordinary edits on the branch. Changes to what the forge holds are kept as an **overlay**, copy on write: `.skein/` records only the fields that deviate, each with the upstream value it was based on, and everything else still comes from the forge.

- `check` reports an overlay whose upstream value has since changed, as a merge would report a conflict.
- Views and charts on the branch show the plan with the overlay applied, and can show it beside the current plan.
- When the plan is adopted, `skein apply` writes the overlay's values to the forge through the adapter and removes them from `.skein/`; a plan that is not adopted is a branch that is never merged.
- The schedule itself levels the work (section 10.6): a change of priorities, people or estimates on the branch gives a new schedule, reviewed like any other change. Reassignments on the forge are for a person to make, as an overlay.

#### Full mirror and moving between forges

When it is needed, a project or one person can opt into a **full mirror** of the forge's data (emanspeaks, 2026-11-21), for two purposes:

- **Extended offline work.** `skein mirror` copies everything the forge holds for the project's issues and milestones (every issue and milestone in full: fields, labels, relations and comments, and the reviews and approvals of pull or merge requests; emanspeaks, 2026-11-21) into a forge-neutral plain-text form, in `.skein/mirror/`. Offline, the mirror stands in for the forge: views, `check` and edits work as if it were there. Edits to mirrored values are recorded the same way as overlays, each with the value it was based on. Back online, `skein sync` writes them to the forge, refreshes the mirror, and reports each field that changed on both sides for a decision rather than overwriting either.
- **Moving between forges.** The mirror is the interchange format: `skein mirror` from the old forge and `skein publish` to the new one, each through its adapter, re-create the issues, labels, milestones and relations, with comments where the target allows. Fields the new forge cannot store move into `.skein/`, so nothing is lost, and fields it can store move out of `.skein/` into the forge. A map from old references to new ones (`github:#24` to `forgejo:#24`) is kept in `.skein/`, so citations in items, code and commits keep resolving.

The mirror is per checkout by default (ignored by git, rebuilt by `skein mirror`), so the default of no duplication in the repository holds. A project can choose to commit it instead, for a team working offline together or to keep an archive that outlives the forge; then the mirror is the truth while offline, and `skein sync` is how it gives that back.

`skein` can also create or update issues from items. Projects that do not want issues use items alone.

### 10.5 Projects of several repositories

A project spread over several repositories (a compiler, a website, an editor extension) can have one **planning repository** that holds what they share: the resources and calendars, work that spans repositories (milestones, roadmaps, epics), and the cross-repository views.

- Each repository's `.skein/` names the planning repository, and the planning repository's names the others, by a short project name and a location: a path to a local checkout (a sibling or a submodule) or a remote URL. The repositories can be on different forges.
- **Issues, milestones and pull requests** in other repositories are cited by a qualified reference (`editor#24`). They are forge objects, so they are resolved live through the adapter like the repository's own, with nothing to pin (emanspeaks, 2026-11-21).
- **Items, code and tests** in other repositories are things in git, cited by a qualified reference (`compiler:expr.as.narrow`) and tied to a commit. The items of all the repositories form one network, with a fingerprint of its own, a hash tree over each repository's items as an item's is over its parts. A state of the network is one commit per repository (emanspeaks, 2026-11-21): the project that declares the others is the root of their network and records the state, in a file Skein writes (`.skein/network.toml`), and a commit of the root that changes it is a new state of the network. By default, Skein reads every repository at the recorded state and moves from one recorded state to the next; the states between can be looked at on request (`--current`: each at the commit checked out; `--working`: as the files are), where links may be broken.
- Networks nest: a compiler can be the root of its own, a website of one that includes the compiler, and a workspace of one that includes both. A repository is known by an identity of its own, which it declares, not by the short name a network gives it, so the same repository reached by two paths is one; the root's record holds every repository reached, each once, at one commit, and the project Skein is run for decides. A member that is a git submodule of the root is recorded by git itself.
- Repositories are found by a path (a checkout on disk) or a URL that Skein fetches with git into a cache under `.git/`. Fetching is the default; offline (`--offline`, or a fetch that times out) references into a repository that cannot be read are unresolved: a warning, not an error. A reference whose target does not exist at the recorded state is an error, and `render` shows an unresolved one as its words, marked as unresolved.

### 10.6 Scheduling by availability

Skein's first scheduler placed work by its duration and its predecessors, and leveled people's load afterward, as a proposal (`skein level`). [TaskJuggler](https://taskjuggler.org) schedules the other way round: the people's time decides the dates. That is the better model, and Skein took it (emanspeaks, 2026-12-05, #378). Then it took TaskJuggler's language too, as the plan's format: a file both read gives the same plan where TaskJuggler's result is definite (emanspeaks, 2026-12-06, #457).

**Written anew, in a clean room.** TaskJuggler's code is under the GNU General Public License, version 2 only, and its manual under the GNU Free Documentation License; Skein is MIT. Skein's reader, writer and scheduler are its own: no code is translated and no text of the manual is copied into Skein's code, requirements or documentation. The manual may be read for what TaskJuggler does. Where the manual does not settle a behavior, one agent read TaskJuggler 3's source and reported the behavior in its own words, with the file and lines of each fact and no code, and the copy was then deleted unread by anyone else (#457). A question these reports do not settle is asked on #457 for another such reading, never by reading the source.

**The rule for agreement** (emanspeaks, 2026-12-06): where TaskJuggler's result is definite, Skein's is the same. Where it is ambiguous or arbitrary (an unstable sort, an unseeded random choice, the clock, the host's time zone), Skein follows utf8proj's rigor (section 10.7) or a rule of its own, stated in the requirement, even where that departs from TaskJuggler. A construct of Skein's own that tj3 cannot read is a warning wherever it is used. The feature set is as close to TaskJuggler's as it can be; what #457 decided wins over earlier decisions.

**The model:**

- **The language.** The whole of TaskJuggler's language is read: the project header, macros (expanded as TaskJuggler expands them, inside identifiers and strings too), includes of `.tji` files with their prefixes, every keyword, and its errors as tj3 gives them, with source positions traced through macros and includes (#471).
- **Time in slots, at times of day.** The schedule counts in slots, the project's `timingresolution`, an hour by default. Slots fall at times of day within the working hours (9:00 to 17:00 by default), so work can start in the slot after its predecessor ends, the same day. Time is the plan's local wall-clock time, in the project's `timezone` where it names one, never the host's: a working day of 9:00 to 17:00 is eight one-hour slots every day, daylight saving or not. The default slot follows TaskJuggler's rule for a time zone off the hour (30 or 15 minutes), applied to the project's `timezone`, 60 minutes without one (emanspeaks, 2026-12-07, #472).
- **Three sizes of work, as TaskJuggler's.** `effort` is work put in by the resources allocated; `length` is working time; `duration` is calendar time. Effort and length are rounded to the nearest slot and a duration is truncated, as TaskJuggler rounds; a dependency's `gaplength` is working time and its `gapduration` calendar time (#472, #473).
- **Booking.** Each resource has every slot once: a slot booked to one task is not free for another. The scheduler takes the tasks in order and books each slot by slot, from the first slot its dependencies and their gaps allow, until its size is met; it never takes a booking back.
- **The order of work** is TaskJuggler's: priority, then path criticalness, a task's own criticalness added to the largest over its successors (its ancestors' successors included); resource criticalness is the effort spread evenly over all candidates against the slots they have free in the project's interval after leaves and bookings, and a milestone's is its priority divided by 500. Tasks scheduled as late as possible (`scheduling alap`) are in the same list, each taken once its end is known; work that waits for its own dates is a deadlock, which `skein check` warns of. Late work with nothing to end it by ends with the plan, and is taken only when nothing else can be (Skein's rule, #474).
- **Allocation** is TaskJuggler's: alternatives are picked again for each slot unless `persistent`, `mandatory` resources, and `select` with its modes (`minallocated` by default) (#475). tj3 refuses `limits` in an allocation, a keyword removed from its language. **Shifts**, of resources, tasks and allocations, follow working hours as intervals (#559).
- **Limits, bookings and tracking.** Daily, weekly and monthly limits as TaskJuggler counts them (fixed 30-day months, weeks starting as `weekstartsmonday` says); bookings are time that has happened; work is tracked from `now`, and `complete` and the rest follow from it. Where the plan refers to the current time as TaskJuggler does, the commands that write the plan write the actual date and time in its place, so the committed files hold a fixed date and the same files give the same plan on any day (emanspeaks, 2026-12-07, #476).
- **Dates and containers.** Fixed `start` and `end`, `minstart` to `maxend` checked after scheduling and reported, a container's dependencies passed to its children as TaskJuggler passes them (each child as it is declared), and attributes inherited as TaskJuggler inherits them (#477).
- **Scenarios** are TaskJuggler's, each scheduled, with the plan's views per scenario (#481). **Reports, the journal and the sheets** are read: reports render as Skein's views, the journal maps to the forge's issues and comments, and time sheets to bookings (emanspeaks, 2026-12-06, #482).
- **Cost.** Rates, accounts, `charge` and `chargeset` are TaskJuggler's; Skein's `skein cost` reports them as it does now.
- **Skein writes the plan.** `skein schedule`, `skein time`, `skein apply`, `skein new` and the editors' forms edit the TaskJuggler files in place, at the source position of each value, through macros and includes; a value that comes from a macro's body is not edited, and the command says so (#478).

**Where Skein departs from TaskJuggler, on purpose:**

- **Unsized work** that Skein writes for a work item of the documents is one working day (`length 1d`, written into the file so that tj3 agrees), not a milestone; a task is a milestone only when marked `milestone` (emanspeaks, 2026-12-06).
- **Leads** (negative gaps) are an extension, warned of wherever used, since tj3 cannot read the file (#461).
- **`select random`** takes a fixed seed, `[schedule] seed` in `.skein/config.toml` (tj3 refuses an unknown keyword in the plan), so that the same files give the same plan (emanspeaks, 2026-12-06).
- **Ties between candidates** go to the first written; TaskJuggler's sort is not stable (emanspeaks, 2026-12-06).
- **The slot and the time zone:** counted in the plan's local wall-clock time and the project's `timezone`, never the host's (above). The one difference this makes: a calendar `duration` that spans a change of daylight saving can end an hour from where tj3 ends it, as tj3 counts real hours.
- **Lower limits** (`dailymin` and the rest) are checked, as TaskJuggler's manual says, though tj3 checks none.
- **Every error, not only the first.** tj3 stops at its first error; Skein reports each one it finds and reads on, so that one run shows them all.
- **Reading's quirks** are kept, each with a warning: the text written right before a macro call that expands to nothing is dropped, a `${n}` right after the same `${n}` in a body stays as written, and a time's minutes may pass 59 (`9:75`). Where what tj3 does is not settled, Skein has a rule of its own: an argument with a backslash before a digit or a backslash is put in as written (a warning), and a date's day is checked against its month (an error). In a string, a call that expands to nothing keeps the string's text before it on its line, which tj3 drops with the string's opening quote, so that what follows is misread (a warning; #471).
- **Environment variables** (`$(NAME)`) are read as tj3 reads them, with a warning, since the same files then give a different plan where the variable is set differently.
- **`$(ENV)`** in a plan is read, with a warning: the same files should give the same plan on any machine.

**What stays Skein's, beside TaskJuggler's:**

- **Slack and the critical path**, which TaskJuggler does not compute: how long each task could finish later before what follows it or the end of the plan moves.
- **Explanations** of why each task is where it is (#459), **earned value** (#462) and **the spreadsheet** (#463), section 10.7.
- **The forge's fields, overlays and baselines** (section 10.4), the burn charts, boards and roadmap (section 10.3), and the Markdown half of work (section 10.1).

**What Skein does not take:** TaskJuggler's server (the daemon, `tj3d`, `tj3client`): `skein serve` is Skein's (emanspeaks, 2026-12-06).

**What #457 reversed** (emanspeaks, 2026-12-06 and 2026-12-07): items and TOML as the plan's source (now TaskJuggler's language, with the Markdown half); no times of day (#382; now slots at times of day); late work placed after all other work (now in the one ordered list); alternatives picked once per task (now per slot unless `persistent`); scenarios, time sheets, status sheets, the journal and kinds of leave not taken (now taken, but the daemon); calendar months for monthly limits; giving up after 1830 days (now TaskJuggler's `runaway`, at the project's end).

The stored schedule (`.skein/schedule.toml`) keeps, for each task, its start and end (with times of day where work starts or ends inside a day), its bookings per resource and its criticalness, and `skein load` shows the bookings.

### 10.7 What Skein takes from utf8proj

[utf8proj](https://github.com/alanbld/utf8proj) (MIT or Apache-2.0, Rust) schedules from plain text, and its design documents are worth taking (emanspeaks, 2026-12-06, #458). Skein does not depend on it or send users to it: it takes ideas, or code with attribution, or does what utf8proj does anew, as it did TaskJuggler's, so that the maintenance is Skein's. Read at its release 0.17.0 (2026-02-09): its README, `docs/` (`DESIGN_PHILOSOPHY.md`, `EXPLAINABILITY.md`, `GRAMMAR.md`, `DIAGNOSTICS.md`, `constraint-semantics-v0.md`, `UTF8PROJ_DESIGN_DECISIONS.md`, the comparison with TaskJuggler) and its RFCs 0001 to 0018.

**Taken:**

- **Principles** that fit Skein's own: explain, do not fix; no silent correction; deterministic explanations; explicit over implicit; recomputation over cached state; impossible schedules should be unrepresentable; the schedule a function of the project, its constraints and its progress. They are the rigor section 10.6 follows where TaskJuggler is arbitrary.
- **Explanations** of why each task is where it is (#459), from `EXPLAINABILITY.md`.
- **Date constraints** with its semantics (#460, `constraint-semantics-v0.md`), in TaskJuggler's syntax where TaskJuggler has one.
- **Leads** (#461), as Skein's extension of TaskJuggler's language.
- **Earned value** (#462), and **the spreadsheet export** with live formulas (#463), done better than its own.
- **The now line** on Gantt charts (RFC-0017), and its **diagnostics** by family: Skein's take TaskJuggler's IDs where TaskJuggler has the case, and a code of their own where only utf8proj or Skein has it. Its benchmarks (RFC-0015) may serve Skein's scheduler tests where their licenses allow.

**Not taken:**

- **Its scheduler core:** the critical path, then leveling (RFC-0001, RFC-0005, RFC-0014), the model this section left behind.
- **Its language:** the plan is TaskJuggler's (section 10.6). A container's `depends` is passed to its children, as TaskJuggler passes it, not withheld as in RFC-0003.
- **Resource profiles with rate ranges** (RFC-0004) and **temporal regimes** (RFC-0012), until a need for them is shown.

**How code is taken, if any is:** translated into Zig in a file of its own, with utf8proj's copyright line and license kept in it and in the notice of third-party code, as `vendor/` does for mermaid.js.

## 11. Migration

- **Doorstop:** `skein import doorstop` converts a Doorstop tree (items, links, reviewed fingerprints, `references`) into Skein items and a schema, so a project can switch without losing history or reviews.
- **Existing prose:** a specification or reference already written as Markdown pages is brought in by adding markers to its paragraphs, and existing tests by adding citations, a chapter at a time; what is not yet marked stays narrative text.

## 12. Phases

1. **This design**, accepted by merge.
2. **Core and CLI:** configuration and schema, item files and paragraph items, references in prose, statuses and tombstones, citations, profiles, `check`, `trace`, `coverage`, `review`/`clear`, `approve`, `diff` and `impact`, `export` (JSON, CSV), `import` (Doorstop, CSV). Proven on one chapter of a language specification with its tests, and on an import of an existing set of Doorstop trees. From here, Skein's own requirements are written in Skein.
3. **Rendering and results:** `render` (site and documents for delivery), result import and verification records, external standards and compliance matrices, baselines, the forge adapter for GitHub with CI output.
4. **Planning, first part:** work items, scheduling and the critical path, Gantt, burndown and burnup, boards and the roadmap as rendered pages; the GitHub adapter's planning fields. Proven on Skein's own work and on one other project's roadmap.
5. **Editing:** `new`/`move`/`link`, the language server, the VS Code extension with forms and interactive planning views.
6. **Planning, second part:** resources, calendars and load, time spent, releveling, overlays and `skein apply`.
7. **Wider:** GitLab and Forgejo adapters, the full mirror with `sync` and `publish` between forges, ReqIF export, tested examples, editions side by side, measurements over time.
8. **The web interface and approvals (v0.2.0):** `skein serve` on one's own computer and for a team, the static site's edit mode, how saves reach git, signed approvals and their levels, electronic signatures in `skein serve` and on the forge, Jama Connect (section 9).
9. **Scheduling by availability (v0.3.0):** the scheduler of section 10.6 in place of the first one and of `skein level`, amounts with units, limits and efficiency, alternatives and teams, tracking from a date, the late mode, rates and cost, TaskJuggler's project files in and out; then the plan in TaskJuggler's language, its scheduler agreeing with TaskJuggler's, and what is taken from utf8proj (#469, section 10.7).

## 13. Open questions

Nothing is waiting on a decision. Left to settle with the first code, and to bring to emanspeaks then: the names inside `.skein/` (for example `config.toml`, `resources.toml`, `overlay/`), and the spelling of the paragraph marker and of references in prose.

## 14. Requirements of Skein itself

Skein's requirements are written in Skein's own format, in `docs/swe/requirements/`: what it does today, each requirement cited by the tests that check it, and, more coarsely, what this document commits it to and the code does not do yet (`status=planned`). `skein check` and `skein coverage --profile implemented`, run in Skein's repository, say whether they hold together; CI runs both. This document stays the description of where Skein is going and why; where the two disagree about what Skein does, the requirements are right and this document is to be brought in line.

## 15. Components

The architecture of section 5 as components (%[SWE-057], %[SWE-058]), which makes this document the software design description of NPR 7150.2D for Skein (see [Skein's software documents](software.md)). Each component is an item of the type `design`, linked by `satisfies` to the requirements it meets, and cited by its main source files (`// implements: DES-005`); `skein trace DES-005` shows both, and the [traceability](traceability.md) page has the matrix. Every requirement of `docs/swe/requirements/` is satisfied by one component: the one its chapter, or its part of a chapter, is about.

%design[DES-001 satisfies=principle.plain-text,principle.git-only,principle.forge-neutral,principle.schema-driven,principle.prose-friendly,principle.compatible,principle.deterministic,principle.one-codebase,principle.no-silent-mistakes,principle.any-input,release.sbom] **The program.** One Zig program, `skein`, built with the pinned Zig release and nothing fetched (section 2). `src/__main__.zig` reads the command line (`src/cli/`) and hands each command to its entry in `src/commands/`, which returns its text and exit status; git is run as a program (`src/git.zig`), and the files are the only state.

%design[DES-002 satisfies=project.root,project.config,project.paths,standards.read-only,standards.waivers,standards.external,project.files-by-name,project.unknown-keys,project.toml,project.toml.diagnostics,project.toml.places,schema.item-type,schema.categories,schema.statuses,schema.tombstone,schema.attributes,schema.attribute-lists,schema.verification,schema.link-type,schema.profile,schema.reserved-names,schema.cross-check] **Project and schema.** `src/Project.zig` finds the project from the working directory or `--root` and reads `.skein/config.toml`, with the templates it uses; `src/schema/` reads the item types, link types and profiles, and `src/toml/` is the TOML reader and writer (section 4.1).

%design[DES-003 satisfies=markdown.blocks,markdown.line-ends,markdown.yaml-front-matter,items.marker,items.marker.inline,items.list-entries,items.marker.bold,items.marker.types-only,items.marker.words,items.marker.repeated,items.file,items.file.keys,items.file.not-items,items.sources,items.sources.nested,items.reference,items.reference.narrative,items.citation,items.citation.directory,planning.tj.items] **Items, references and citations.** `src/markdown/` reads markers, lists, fences and references in Markdown; `src/graph/` builds the graph of items, parts, links and citations from the sources, each file read by the innermost source that holds it (`src/sources.zig`; `Builder.zig`, `walk.zig`, `item_file.zig`, `Citations.zig`), and the tasks of the plan's TaskJuggler file, each joined to the work item of the documents that is its other half (`tasks.zig`), with each item's fingerprint (sections 4.2 to 4.6).

%design[DES-004 satisfies=examples.marked,examples.parts,examples.messages,examples.coverage,items.marker.mistakes,items.text-extent,items.parts,items.parts.names,items.parts.text,items.removed,items.aliases] **Tested examples.** Example blocks are read with the items (`src/schema/Example.zig`, `src/graph/`) and written out for a project's test driver by `skein examples` (`src/commands/examples.zig`).

%design[DES-005 satisfies=check.performance,check.report,check.exit-status,check.schema-first,check.ids,check.removed-ids,check.type-rules,check.attributes,check.links,check.references,check.citations,check.removed-exempt,check.aliases,check.other-repositories,check.warnings,check.formats] **Checking.** `skein check` (`src/commands/check.zig`) runs the checks of the graph (`src/graph/checks.zig`), of citations, approvals, documents' maturity, the network and planning, into one report (`src/Report.zig`).

%design[DES-006 satisfies=fingerprint.content,fingerprint.normative,fingerprint.parts,fingerprint.layout,review.per-link-type,review.state,review.commands,review.records,review.records.stale,approval.record,approval.records,approval.current,approval.status,citations.review,approval.approvers,approval.roles,approval.signed,approval.e-signature,approval.in-order] **Reviews and approvals.** Fingerprints, reviewed links and approvals, kept as record files in `.skein/` (`src/graph/Reviews.zig`, `Approvals.zig`, `record_files.zig`, `signatures.zig`), written by `skein review`, `clear` and `approve` (section 6).

%design[DES-007 satisfies=cli.commands,cli.options,cli.exclusive,cli.completion,trace.item,trace.closure,trace.json,coverage.expected,coverage.parts,coverage.expected-of,coverage.profile,coverage.reports,coverage.json,coverage.markdown,diff.changes,diff.history,impact.reach,diff.formats,baseline.tag,baseline.refusals,baselines,baseline.list,export.json,export.csv,export.profile,export.reqif,export.xlsx] **Queries and exports.** `trace`, `coverage`, `diff`, `impact`, `baseline` and `export` (`src/commands/`), with the coverage counts in `src/graph/coverage.zig`, the changes between commits in `src/graph/changes.zig` and `src/history.zig`, the JSON, CSV, ReqIF and xlsx writers in `src/output/`, and the plan's workbook in `src/planning/workbook.zig`.

%design[DES-008 satisfies=html.blocks,html.headings,html.lists,html.code,html.tables,html.inline,examples.command,render.markdown,render.markdown.markers,render.markdown.references,render.markdown.item-files,render.controlled,ci.engineering-docs,render.editions,render.markdown.output,render.site.pages,render.site.policy,render.site.index,render.site.relative,render.generated,render.generated.list,render.generated.matrix,render.generated.matrix-columns,render.generated.history,render.generated.coverage,render.burn,render.earned-value,render.board,render.roadmap,render.gantt,control.maturity,control.gates,render.control,render.mermaid,render.documents,render.profiles,render.order] **Rendering.** `skein render` (`src/render/`, `src/html/`): Markdown with its markers made readable, HTML, the site, controlled documents with their control table, the pages generated from the graph (lists, matrices, coverage, plans, charts), and the order of the documents (section 8).

%design[DES-009 satisfies=serve.site,serve.edit,serve.check,serve.save,serve.save.notice,serve.save.warnings,serve.team,serve.sign-in,serve.access,serve.policy,serve.sessions,serve.approve-sign-in,serve.static-edit,serve.static-forge,serve.api,serve.local] **The web interface.** `skein serve` and `skein api` (`src/serve/`): the site live from a checkout, editing in a browser, saves reaching git through worktrees, signing in and approving; the static site's edit mode runs Skein built for WebAssembly (section 9).

%design[DES-010 satisfies=move.everywhere,move.parts,move.item-files,move.records,move.refusals,move.aliases,new.numbered,new.named,new.file,new.marker,new.refusals,link.add,link.marker,link.front-matter,link.refusals] **Editing commands.** `new`, `move` and `link` (`src/commands/`, `src/edit/`) write markers, front matter and citations, so that no one edits IDs or fingerprints by hand; the editors' forms use the same code.

%design[DES-011 satisfies=lsp.taskjuggler,planning.tj.editors,lsp.lifecycle,lsp.projects,lsp.diagnostics,lsp.definition,lsp.references,lsp.hover,lsp.completion,lsp.rename,lsp.lens,lsp.fixes,lsp.items,lsp.views,lsp.planning,lsp.preview,lsp.standards,lsp.graph,lsp.forms] **The language server.** `skein lsp` (`src/lsp/`): diagnostics, definitions, references, hover, completion, rename, code lenses, quick fixes, and Skein's own requests for the editors' views, over JSON-RPC.

%design[DES-012 satisfies=vscode.taskjuggler,vscode.mcp,vscode.chat-context,vscode.agent-instructions,edit.vscode,vscode.server,vscode.projects,vscode.tree,vscode.views,vscode.status,vscode.planning,vscode.preview,vscode.graph,vscode.forms,vscode.discoverable,vscode.commands,vscode.tools] **The VS Code extension.** `editors/vscode/`, TypeScript bundled by esbuild: it starts `skein lsp` from the program it carries, gives the Items view, forms, trace, coverage, the plan and the graph, and offers `skein mcp` to VS Code's agents.

%design[DES-013 satisfies=planning.work-items,planning.roles,planning.amounts,planning.link-roles,planning.modes,planning.checks,planning.schedule,planning.slots,planning.sizes,planning.booking,planning.order,planning.capacity,planning.limits,planning.critical-path,planning.as-of,planning.late,planning.tj.checks,planning.tj.inheritance,planning.tj.unsized,planning.tj.runaway,planning.tj.schedule-checks,planning.tj.fail-warn,planning.tj.bookings,planning.tj.progress,planning.tj.shifts,planning.tj.scenarios,planning.tj.scenario-views,planning.tj.sheets,planning.tj.journal,planning.tj.journal-forge,planning.tj.reports,planning.tj.edit,planning.tj.time-spent,planning.tj.links-written,planning.tj.moves-written,planning.tj.new-task,planning.tj.export,planning.tj.adopt,planning.tj.migrate,planning.tj.order,planning.tj.allocation,planning.stored,planning.schedule-checks,planning.repository,planning.span,planning.time,planning.time-report,planning.forge,planning.forge-fields,planning.overlay,planning.apply,planning.views,planning.burn,planning.resources,planning.people,planning.alternatives,planning.calendar,planning.load,planning.overallocation,planning.cost,planning.earned-value,planning.taskjuggler,planning.tj.language,planning.tj.import,planning.tj.plan,planning.tj.milestones,planning.tj.time,planning.tj.leads,planning.tj.source] **Planning.** Work items, resources and calendars, the scheduler by availability, cost, time spent, progress and what-if overlays (`src/planning/`), TaskJuggler's files in and out (`src/taskjuggler/`: its language scanned, parsed and built into a plan as tj3 builds one, then read into Skein's terms), and the commands that show and change them (section 10).

%design[DES-014 satisfies=mcp.protocol,mcp.tools,agents.todo,agents.instructions] **Agents.** `skein mcp` (`src/mcp/`), Skein's commands as Model Context Protocol tools, and `skein agents` (`src/agents/`), which writes what coding agents should know of a project into `AGENTS.md`.

%design[DES-015 satisfies=links.repositories,network.declared,network.record,pin.command,pin.refusals,network.identity,network.reached,network.submodules,network.reviews,network.site,network.fetched,network.offline,network.states] **Other repositories.** The network of repositories a project declares (`src/network/`): each read at its pinned commit, by path or by URL through a cache, `skein pin`, and `.skein/network.toml` (section 10.5).

%design[DES-016 satisfies=results.import,results.formats,results.junit-tap,results.kept,results.mapping,results.verdicts,results.recorded,results.stale,results.rendered,verification.records,verification.coverage,results.unmatched] **Test results.** Results files read and recorded (`src/results/`: JUnit, TAP and Skein's own), `skein result`, and what the results say of the items (section 4.5).

%design[DES-017 satisfies=forge.refs,forge.adapter,forge.check,forge.render,forge.approvals,forge.bot-approvals,forge.gitlab,forge.write.fallback,forge.token-host,forge.gitlab-requirements-api,forge.jama,forge.jama-host,forge.forgejo,forge.gitlab-requirements,forge.mirror,forge.sync,forge.publish,forge.moved,forge.offline,forge.bugs,forge.bugs.shown] **The forge.** The adapters for GitHub, GitLab, Forgejo and Jama Connect (`src/forge/`): issues and pull requests, the mirror, `sync` and `publish`, overlays applied, GitLab's requirements (sections 7 and 10.4).

%design[DES-018 satisfies=templates.builtin,templates.use,templates.commands,templates.includes,templates.documents,templates.standards-provided,templates.init,templates.init-options,templates.npr,templates.nasa-std-8739.8b,templates.nasa-std-7009b,templates.nist-ai-rmf,templates.npr7150.2d-ai,templates.human-rating,templates.npr7123.1d,templates.npr7120.7a,templates.npr7120.5f,templates.eject] **Templates.** The built-in templates (`templates/`, listed in `templates/__root__.zig`), with their options, documents and standards (`src/template/`), and `skein init` and `skein template`.

%design[DES-019 satisfies=import.place,import.doorstop.items,import.doorstop.type,import.doorstop.fields,import.doorstop.reviews,import.doorstop.refusals,import.doorstop.headings,import.doorstop.statuses,import.csv.rows,import.csv.reader,import.csv.type,import.csv.all-or-nothing,import.reqif,import.jama] **Importing.** `skein import` (`src/import/`, `src/commands/import_*.zig`): Doorstop, CSV, ReqIF, Jama Connect, GitLab's requirements and TaskJuggler (section 11).

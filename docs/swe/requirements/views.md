# Views: trace, coverage, diff, impact, export, render

The user documentation is in `docs/commands.md`.

## The command line

%req[cli.commands]
Skein shall be one program that takes a command as its first argument. Without a command, and for `help`, `--help` or `-h`, it prints the commands and options; `version` and `--version` print Skein's version. An unknown command is reported by name. `skein COMMAND --help` (or `-h`, among its other arguments or alone) prints that command's lines of the usage and the options that are for it, and does nothing else; for a command the usage has no line of, the whole usage (#412).

%req[cli.options]
An unknown option, an option that does not belong to the command, and an option that is missing its value shall each be reported by name, and the command shall do nothing. So shall an option whose value is another option (`--root --json`), a single-dash option (`-v`; a word of its own such as `-` or `-2` is no option), and an option that takes one value given twice; `--results`, `--evidence`, `--template`, `--option` and `--proxy` may be given more than once (#353).

%req[cli.exclusive]
Options that cannot go together, and an option that would be ignored without another, shall be refused, and the command shall do nothing: `--current` with `--working`; `--json` with `--markdown`; `--alias` with `--no-alias`; `review` and `clear` with both IDs and `--all`, or neither; `baseline --message` without a name; `impact` with more than one commit; `render --controlled` without `--format document`; `render --edit` without `--format html` and `--wasm`, and `--wasm` without `--edit`; `approve --from-pull-request` with items, `--by`, `--on`, `--as` or `--sign` (the number may be written `#12`); `lsp` with anything but `--stdio`, which editors pass; `serve --sign-in forge` without `--url`, `--sign-in oidc` without `--issuer` and `--url`, and a `--listen` or `--port` that is not an address or a port. (`principle.no-silent-mistakes`.)

%req[cli.completion]
`skein completion SHELL` (`bash`, `zsh`, `fish` or `powershell`) shall print a script that, loaded in that shell, completes Skein's commands, each command's options, the values of options and arguments that are fixed choices, file names where a command takes a file, and the project's item IDs, item types, link types, profiles and template names. Completion shall read only the project's files: it runs no git command and reaches no network.

## Trace

%req[trace.item]
`skein trace` shall show one item: its type, category and status, its location, its fingerprint, its attributes, the item that contains it and its own parts, the links from it and to it with their review states, the items its text refers to, the items whose text refers to it, the places in narrative text that refer to it, its approvals (each with its role, and the roles still to approve), its former IDs, and its citations.

%req[trace.closure]
`skein trace` shall also show everything above the item (the items its links lead to, through any number of links) and everything below it (the items that lead to it), each item once, nearest first, including when links form a loop.

%req[trace.json]
With `--json`, the information shall be given as JSON, including the text of the item, the results of the item and its approvals with who gave them and when; the former IDs, the role of each approval and the roles still to approve are in the text only.

## Coverage

%req[coverage.expected]
For each link type and citation set marked as expected, and each item type it applies to, `skein coverage` shall count the items that have such a link pointing to them or such a citation, in total and per category, and list the items that have none. Removed items are not counted.

%req[coverage.parts]
An item with parts shall also count as covered when every part that the expectation applies to is covered. A part is covered either directly or, in turn, through its own parts. Removed parts are not counted. An item with no part that the expectation applies to is covered only by a link or citation of its own.

%req[coverage.expected-of]
An expectation may apply to some of the items of its `to` types only: `expected = { where = { ATTRIBUTE = VALUE } }` to the items whose attribute has the value (one of several, given as an array; `verification`, `category` and `status` may be named too), and `expected = { profile = "P" }` to the items of a profile, which must exist. Coverage counts only the items it applies to; `expected = true` applies to all.

%req[coverage.profile]
With `--profile`, only the items of that profile shall be counted (a part only when its whole is in it, %[schema.profile]).

%req[coverage.reports]
Coverage shall report and not fail: the exit status is 0 whatever the numbers are.

%req[coverage.json]
With `--json`, `skein coverage` shall give its counts and lists as JSON, the numbers its text gives, but for the results that belong to no item, of which it gives only how many: for each expectation, what is covered and what is not, for tools and agents (the MCP server's `coverage` tool gives it so).

%req[coverage.markdown]
With `--markdown`, `skein coverage` shall give the same counts as one Markdown table, followed for each expectation by the list of the items that are not covered, in a section that is folded until opened, and, when there are results, a table of them and of what is verified as its method requires, the items that failed, and the review gate's text. It is meant for the summary of a CI job or a comment on a pull request.

## Changes

%req[diff.changes]
`skein diff` shall list the items added, removed and changed between a commit and the current files, or between two commits. The content of an item has changed when its fingerprint differs. A different type, status, different links, attributes or verification method are each named as that kind of change. An item that was given the status of a removed item is listed as removed.

%req[diff.history]
The project at a commit shall be read from git by the same code that reads the current files, without changing the working tree. A commit from before the project existed is an empty project, and a commit unknown to git is refused.

%req[impact.reach]
For the items removed or changed in content, `skein impact` shall list every item below them that is not itself among the changes, every item whose text refers to them, the reviewed links to them that are now suspect, and their citations.

%req[diff.formats]
`diff` and `impact` shall give their result as text, as JSON, or as Markdown for a pull request.

## Markdown as HTML

Skein turns Markdown into HTML with code of its own, which nothing is fetched for. It covers what documents of requirements and specifications use, as GitHub shows it; it is not a complete CommonMark renderer.

%req[html.blocks]
Skein shall render the blocks it reads as HTML: paragraphs, block quotes (their content read as Markdown again), thematic breaks, and HTML blocks passed through as they are. Front matter is left out. A file with CRLF line ends gives the same HTML as with LF. What is inside more than 256 block quotes and list entries is rendered as escaped text in a paragraph (#501).

%req[html.headings]
A heading shall get an anchor as GitHub makes it: in lowercase, punctuation left out, spaces as hyphens; a second heading of the same name gets `-1`, a third `-2`. The first heading of level 1 gives the document its title.

%req[html.lists]
Lists shall be rendered ordered or unordered, an ordered one from its first number, with each entry read as Markdown of its own, so lists nest. In a list without blank lines between entries, an entry's first paragraph is not put in a paragraph element.

%req[html.code]
Fenced and indented code blocks shall be rendered with their lines as they are, escaped, and a fenced block's language given as the class `language-` and its name.

%req[html.tables]
Tables shall be rendered with their header, their rows, and the alignment of each column from its delimiter row. A `|` in a code span or after a backslash does not end a cell. Lines that start with `|` and have no delimiter row are a paragraph.

%req[html.inline]
Inline Markdown shall be rendered: emphasis and strong with `*` and `_` (not `_` inside a word), strikethrough with `~~`, code spans, links with an optional title, images, autolinks in angle brackets, bare `http://` and `https://` URLs, raw inline HTML passed through (emanspeaks, 2026-12-11, #499), backslash escapes, and hard line breaks. Text is escaped, and character references such as `&copy;` are kept. For a site, a relative link to a `.md` file can be made one to the `.html` file, its anchor kept. A link or image only goes to `http`, `https`, `mailto`, a relative address, a fragment, or `skein` (an item in the VS Code extension's views), the scheme read as a browser reads it (tabs and line breaks dropped); any other (`javascript:`) is written as the link's text or the image's description (#499). What is inside more than 256 links and emphasis is rendered as escaped text (#501).

## Baselines

%req[baseline.tag]
`skein baseline NAME [--message TEXT]` shall make an annotated git tag `NAME` of the commit checked out, whose message starts with `skein baseline NAME`, then gives the message, and then what the project held: its number of items and what `skein coverage` counts. The tag is made in the local repository only; Skein says how to share it. `skein diff` and `skein impact` take a baseline's name as they take any commit.

%req[baseline.refusals]
`skein baseline` shall refuse, and make no tag, when the project is not in a git repository, when the name cannot be a tag, when a tag of that name exists, when the project has changes that are not committed, and when `skein check` reports problems: a baseline is of a committed state without problems.

%req[baselines]
When the plan takes values from the forge (its work items' issues: assignees, a milestone and the day it is due, whether closed; `planning.forge-fields`), `skein baseline NAME` shall first write what the forge says of each to `.skein/baselines/NAME.toml`, commit that file alone, and tag that commit; with `--offline`, what the forge last said, and the file says so. It says how many issues it froze, and how many the forge said nothing of, which are not frozen. A project read as a baseline (an edition of it, `render --editions`) takes those values, not the forge's now; a baseline that froze nothing, or was made before, is read as before. (Design, section 6; issue #298.)

%req[baseline.list]
`skein baseline` without a name shall list the baselines, oldest first, with their dates: the tags whose message starts as a baseline's does. Other tags are not listed.

## Examples

%req[examples.command]
`skein examples --out DIR` shall write the code of each example that is not removed to a file of its own in `DIR`, named after its ID with the extension the example type gives for its language (else the language itself), and `examples.json`: for each, its ID, file, language, whether it must be accepted or rejected, the items it shows (its links of the type's link type, or all its links when the type gives none), its source file and line, and the messages it must give (`examples.messages`; none when the type names no `message`). Skein runs none of them.

## Export

%req[export.json]
`skein export` shall give the whole graph as one JSON document: the item types and link types, and every item as `trace` shows one.

%req[export.csv]
`skein export` shall also give the items, the links and the citations as CSV, one row each. An item row has the containing item, a column per attribute, and the text. A link row has its review state.

%req[export.profile]
With `--profile`, an export shall hold only the items of that profile, with their links and citations.

%req[export.reqif]
`skein export reqif` shall give the items as ReqIF 1.2 (OMG), for DOORS and other requirements tools: a spec object type per item type, with string attributes for the ID, the category, status and verification method where the type has them, and each declared attribute, and an XHTML attribute `ReqIF.Text` for the text (a paragraph to each block; the name DOORS and Jama Connect take for an object's text); a spec object per item; a spec relation type per link type and a spec relation per link between exported items; and a specification per document (an item file's directory, for items of their own), its items in order with their parts under them. Identifiers come from the IDs, so that the export of a later commit updates the same objects; `LAST-CHANGE` is the time of the last commit of the item's file, or of the last commit, or a fixed time outside a repository, so that the same files give the same bytes. (Issue #102.)

%req[export.xlsx]
`skein export xlsx --out FILE` shall write the plan as an Office Open XML workbook (ECMA-376) whose dates are live formulas: a sheet `Tasks`, a row per work item with its ID, title, mode, length in working days, start and end, the start and end Skein scheduled, whether they differ, and the times of day it starts and ends where it has them; a sheet `Links`, a row per dependency with its kind, its lag in working days and its gap in calendar days, negative for a lead; a sheet `Calendar` with the plan's holidays and days of absence, and its days of the week off, named `Holidays` and `Weekend`; a sheet `Gantt`, a column a day (a week for a plan of more than a quarter) whose cells are filled by conditional formatting between each task's start and end in `Tasks`, so that the bars move with them; where the plan has people, a sheet `People` with their rates, a sheet `Cost` with each booking's hours at the rate its person has in `People` and their total, and each task's cost in `Tasks`, all by formulas; and with a baseline (`--baseline NAME`, else `[schedule] baseline`), a sheet `Earned value` with each row of `planning.earned-value`: its budget, planned value, earned value and actual cost as values, and its variances, indices and estimates as formulas on them. A float task whose dependencies, and those of the tasks it is part of, are all finish to start or start to start starts by a formula (`WORKDAY.INTL` over the calendar) on the latest of them, from the end, or the start, of what it depends on, with the lag and gap of `Links` (work that ends within a day, or a task of calendar time after it, starting that day); it ends by a formula after its length in working days, or in calendar days where it has a span in calendar time; a float parent starts and ends by a formula on the earliest start and the latest end of its parts; every other date is a value. Each formula keeps the date Skein gave as its cached value, and the workbook asks to be calculated when opened, so that changing a length, a lag, a fixed date or a holiday moves what follows it. (Issue #463.)

## Render

%req[render.markdown]
`skein render --out DIR` shall write every Markdown file of every source to `DIR`, under the path the file has in the project, as Markdown for a site generator. Text that is not a marker or a reference is written unchanged, byte for byte, including its line endings.

%req[render.markdown.markers]
In a rendered document, each marker shall be replaced by an anchor named after the ID of the item, followed by the ID as a link to that anchor and, when the marker gives them, the category and the status. A marker inside a code block is not an item and is left unchanged.

%req[render.markdown.references]
Each reference, in the text of an item or in narrative text, shall be replaced by a Markdown link to the item, showing the words the reference gives or else the ID. The link is the anchor alone for an item in the same document, and otherwise the relative path to the file of the item, with the anchor when that file is a document. A reference to an item of another repository links to it on that repository's site (`network.site`), and is its words without a link when the repository gives no site. A reference to an item that cannot be found, here or in another repository, is its words marked as unresolved: an HTML `span` of the class `skein-unresolved`, whose title names the reference, which the site shows in red.

%req[render.markdown.item-files]
A rendered item file shall start with YAML front matter that gives the ID as the title, in place of the TOML front matter, followed by the category and status when the item has them, and the text. A file in a source of item files that is not an item is written unchanged.

%req[render.controlled]
With `--controlled`, `skein render --format document` shall write only the controlled documents (their front matter gives `document` and `revision`), each named after its identifier and revision (`SE-PLAN-B.html`), and `documents.tsv` listing each file, identifier, revision, title and source. (Issue #266.)

%req[ci.engineering-docs]
Skein shall have a GitHub Action (`action.yml` at the root of its repository) that gets a release of Skein (or a program it is given), runs `skein check` (failing the run on problems unless told not to) and `skein coverage`, renders the controlled documents (`render.controlled`), prints each to PDF with the runner's Chrome, and keeps them, with `documents.tsv` and the coverage as Markdown and JSON, in one archive (`engineering-docs.zip`) as an artifact of the run. The release it gets shall be checked before it runs: its SHA-256 sum, the signature of the sums by the key in the action's own checkout, and GitHub's attestation (`tools/verify-release.sh`); a download that fails any of them is refused. Chrome prints in its sandbox, and without it only where the runner does not let the sandbox start, with a warning (#504). `skein init` shall write a workflow that uses it (`.github/workflows/skein.yml` at the top of the repository) when the repository's `origin` is on GitHub and there is none yet. (Issue #266.)

%req[render.editions]
With `--editions`, `skein render` shall also render each baseline, from the files of its commit, into `DIR/editions/NAME/` in the same format, without results, and write a page there (`index.md`, or `index.html` for the HTML formats) that lists the files as they are now and then the baselines, newest first, with their dates and links; a baseline that cannot be rendered is said so and left out. An edition shows a baseline as it was, so it is not editable: with `--edit`, only the files as they are now get the edit mode. (Issue #103; design section 8.)

%req[render.markdown.output]
`skein render` shall create `DIR` when it does not exist, shall not change any file of the project, and shall say how many files or pages it wrote. Without `--out` it is refused. The formats are `markdown` (the default), `html` (`render.site.pages`) and `document` (`render.documents`).

%req[render.site.pages]
`skein render --format html --out DIR` shall write each document and item file of every source as an HTML page under its own path, with `.html` for `.md`: its markers and references rendered as `render.markdown` gives them, then as HTML, links to `.md` files made links to the pages, the first heading of level 1 (or the ID of an item file) as its title, and a navigation of all the pages. The images and other files of the sources (`.png`, `.svg`, `.jpg`, `.jpeg`, `.gif`, `.webp`, `.pdf`, `.css`) are copied beside them.

%req[render.site.index]
The site shall have a front page that lists its pages with their titles and files, and a page of all the items with, for each, its type, category and status, a link to where it is, the items that link to it with the link type, the items whose text refers to it, and how often narrative text mentions it.

%req[render.site.relative]
Every link and every reference to a file in the site shall be relative, and nothing shall be loaded from another address: the styles are in each page, and follow the reader's light or dark setting. So the site can be served under any address, or opened from disk. The one exception is the edit mode's saving on the forge (`serve.static-forge`), which asks the forge's API when the person saves, and only then.

%req[render.site.policy]
Each page of the site, and each document rendered to stand alone, shall carry a Content-Security-Policy in a `<meta>`: scripts only from the site itself or, inside a page, Skein's own (mermaid.js and its start), allowed by their SHA-256; no plugins, no `<base>`, forms only to the site, images from the site, `data:` or `https:`, connections to the site or `https:` (the edit mode's forge). Raw HTML is kept, so this is what stops its scripts, event handlers and `javascript:` links (emanspeaks, 2026-12-11, #499).

%req[serve.policy]
Every answer of `skein serve` shall carry `X-Content-Type-Options: nosniff` and a Content-Security-Policy header: on a page, `render.site.policy`'s with `frame-ancestors 'none'`, so that no other site frames it; on any other file of the site (a source's SVG), `sandbox` with nothing allowed to run. A page's script that loads it again is a file of the server's (`/_skein/edit.js`), never a script inside the page (#499).

%req[serve.site]
`skein serve [--port N]` shall serve the site `render.site.pages` writes, rendered in memory from the project's files, on this computer by default (127.0.0.1, port 8080 by default), or for a team on another address (`serve.sign-in`), until it is stopped. It takes `render`'s `--profile`, `--results`, `--implementation`, `--implementation-version`, and the options for other repositories (`--current`, `--working`, `--offline`). Before it answers for a page, it shall render the site again when the files the project reads have changed since it last did (`.skein/`, the Markdown of its sources, the files its citation sets read by their endings, its results, its plan and the files the plan includes (#480): their paths, sizes and times of change; every file but git's own and the directories `check` skips until the project has been read), and each page shall ask every second whether they have and load itself again when they have; the asks within one second are answered from one look at the files (#304). A configuration or schema with problems shall be a page that says them, served until they are fixed. It shall write no file but what is saved from a page (`serve.edit`). (Issue #278; #105.)

%req[serve.edit]
Each page of `skein serve` of a document or item file shall offer to edit the file's Markdown, and each item on a page, and a new item, in a form built from its type as the language server's forms are: its category, status, verification method, attributes and links, and for a new item its type, ID, text, and the document it goes at the end of. A save shall write the file, or the values into the item's marker or front matter, as an editor's form does, or start the new item as `skein new` does. A file of a read-only source, or that is not a file of a source, shall not be written; nor shall a file that changed since the page read it, which the page says, nothing being saved. While a form or file is open, the page shall not load itself again. (Issue #279; #105.)

%req[serve.check]
While a file or a form is edited in `skein serve`, the page shall show what `skein check` finds with the file as typed, or the item as the form would write it, without saving it: the problems of that file with their lines, and how many the other files have. (Issue #279.)

%req[serve.save]
A save from `skein serve` shall reach git as the project's `[serve] save` says (`pull-request` by default where the project names its forge, `branch` where it does not; emanspeaks, 2026-11-27). With `commit`, each save shall be a commit, of the files it wrote, on the branch changes go to (`[serve] branch`, or the branch checked out when it started). With `branch` or `pull-request`, a save shall go into a change, a branch `edit/NAME` started from that branch, and be committed there; the page shall offer to start a change when none is checked out, to open, leave and abandon one, and to merge it into the branch (`branch`) or to push it and open a pull request on the forge (`pull-request`). A change is named in lowercase letters, digits and dashes, and a save when none is open asks for its name; merging a change makes a merge commit (`--no-ff`, "Merge change NAME") and deletes its branch. Without git, or in a directory git ignores (another's repository), a save shall be written and not committed; a save that changes nothing shall commit nothing. (Issue #280.)

%req[serve.save.notice]
After a save or an approval from `skein serve`, the page shall say where it went, in a notice that stays, as pages load again, until it is dismissed: the commit's short id and the branch it is on; for a change, the change, its branch, the branch it goes into and what comes next (**Merge into** that branch, or **Propose**); for an approval, its record; without git, that it was written and not committed; that nothing was committed when nothing changed; and why something could not be done. The reply to the save shall carry these. (Issue #443.)

%req[serve.save.warnings]
None of the ways of saving can be enforced in a checkout, so `skein check` shall warn where one was not followed, from the commit that set `[serve] save`, and refuse nothing. With `commit` and `[serve] editors`, it warns of commits to the sources by anyone not listed, by the author's name or e-mail. With `branch` or `pull-request`, it warns of commits straight on the branch changes go to that were not merged from a change; a squashed pull request, `(#N)` at the end of its subject, counts as merged. (Issue #280.)

%req[serve.team]
`skein serve` shall keep each change in a git worktree of its own, under the repository's git directory (`skein/changes/NAME`), so that the checkout that serves stays on the branch changes go to and several people's changes are edited at once, each person with their own open change, whose site the pages show. Commits and approvals made from its pages shall carry the name of the person signed in, or git's user on this computer alone. An item whose type asks for approvals shall be approved from its form, as `skein approve` approves it, and saved as an edit is. When the branch changes go to has an upstream, it shall be pulled before a change starts from it and pushed after a merge or a commit to it. (Issue #281.)

%req[serve.sign-in]
`skein serve --listen ADDR` on an address other than this computer's own, `127.0.0.1` (the one %[serve.local] answers for; not `127.0.0.2` or `::1`), shall be refused without `--sign-in` and `--url`. With `--sign-in proxy`, the person is the one a header names (`X-Forwarded-User` and `X-Forwarded-Email`, or the headers `--user-header` and `--email-header` name), believed only from the proxy's addresses (`--proxy`, this computer's by default). With `--sign-in forge`, people sign in with the project's forge (GitHub, GitLab, Forgejo) through OAuth's authorization code flow, coming back to `URL/_skein/oauth`, the app's id and secret taken from `SKEIN_OAUTH_CLIENT_ID` and `SKEIN_OAUTH_CLIENT_SECRET`, a `state` that only a sign-in begun there is accepted with, and a session kept in an HTTP-only cookie until it ends (%[serve.sessions]). Anyone shall read the pages; a request that changes or approves anything shall be refused unless someone is signed in, and the pages offer to sign in when nobody is (emanspeaks, 2026-11-27, #288). A sign-in that fails shall be said on the server's output, one line naming the provider, the step (`state`, `authorization`, `token exchange`, `user`, `sign-in again`) and why, never the code, a token or the secret; an `error` the provider sends back is repeated only when it is an error code (#408). The page a sign-in returns to shall be one of the server's own, starting with one `/` and never `//` or `/\`, with no backslash or control character, or else the front page (#500). A sign-in shall come back only to the browser that began it: its `state` is also kept there in a cookie for the ten minutes a sign-in may take, and one that comes back without it is refused, so that nobody can sign another person in as themselves (#505). States and session tokens come from the system's secure randomness, and without it nobody is signed in (#505). (Issue #281.)

%req[serve.access]
A request that changes or approves anything shall be refused, saying why, unless the person signed in may change the project: with `--sign-in forge`, the forge must let them push to the project's repository (GitHub's and Forgejo's collaborator permission `write`, `maintain`, `admin` or `owner`; GitLab's access level Developer or more), asked once at sign-in with Skein's own access to the forge and kept with the session, a forge that cannot be asked counting as no; and when the project lists `[serve] editors`, by login or e-mail, they must be one. A change shall be merged, proposed or abandoned only by the person who started it or one of `[serve] maintainers`. The lists are read from the checkout that serves, never from a change. On this computer alone, nobody signs in and nothing is refused. (emanspeaks, 2026-12-11, #497.)

%req[serve.sessions]
A session of `--sign-in forge` or `oidc` shall end when it has not been used for 12 hours, or 7 days after its sign-in (`--session-hours` and `--session-days` give others); a request with an ended session is someone not signed in, who signs in again. A sign-in begun and not finished in 10 minutes shall be refused when it comes back, and no more than a thousand shall be under way at once, the oldest forgotten past that; what ends is freed, so that what the server holds for sign-ins stays bounded whoever reaches it. (emanspeaks, 2026-11-27, #303.) A request's body shall be read only once the sign-in lets the request through, and be at most 64 KiB, or 64 MiB for a request that carries a file's text, a larger one refused with 413; a client that takes more than 30 seconds to send its request, or 120 to take the answer, has its connection shut, so that slow clients hold none of the server's workers longer (#500).

%req[serve.approve-sign-in]
`skein serve --sign-in oidc --issuer URL` shall sign people in with an OpenID Connect provider found by its discovery document, reading who they are and when they signed in from the ID token the token endpoint gives. With `[serve] approve_sign_in = "again"`, approving an item whose approval must be signed shall send the person to sign in again (`prompt=login`, `max_age=0`) unless they did in the last five minutes for no other approval; a sign-in the provider says is older is refused, and so is one whose ID token does not say when the person signed in (`auth_time`; #445). `skein serve` shall refuse to start with that setting and a sign-in that cannot be asked for again. (Issue #288.)

%req[serve.static-edit]
`skein render --format html --edit --wasm FILE` shall make pages that edit the project's files with no server: skein built for WebAssembly (`zig build wasm`; a release's `skein-vVERSION-wasm32-wasi.wasm`), the project's text files that `check` reads (its configuration and schema, the Markdown of its sources, the files its citation sets read by their endings, its results, its plan and the files the plan includes, #480; not the rest of the repository, #304), and the scripts that run skein in the page over those files go into the site under `_skein/`, and every page loads them. The pages shall edit files and items as `skein serve`'s do (`serve.edit`, `serve.check`), each request answered by `skein api` in the page; what is saved shall be kept in the browser, listed with a link to download each changed file, and forgotten when it is discarded or once it is saved on the forge (`serve.static-forge`). The pages are not rendered again after a save: they show the files as they were rendered. A file that is not a WebAssembly module is refused. `render` says how many files the pages carry, and their size. (Issue #282; #105.)

%req[serve.static-forge]
Where the project names its forge, the static site's edit mode shall offer to save the changes kept in the browser on the forge, through its API, with a token the person gives that is kept for the browser's session only: in a change, a branch `edit/NAME` from the branch changes go to, proposed in a pull request (GitHub, Forgejo) or a merge request (GitLab), with `[serve] save` `pull-request` or `branch`; in a commit on that branch with `commit`. Files are created, updated and removed at the project's place in the repository, one commit for all of them. The branch is `[serve] branch`, else the one checked out when the site was rendered, else the repository's default; `skein render --edit` writes these settings to `_skein/forge.json`. Once saved, the changes are forgotten in the browser, and the page offers to open the pull request or the commit. (Issue #283.)

%req[serve.api]
`skein api GET|POST PATH [QUERY]` shall answer one of `skein serve`'s editing requests (`page`, `source`, `check`, `form`, `preview`, `save`, `approve`, `change`) on the project, as `skein serve` answers it for someone on this computer alone, its body read from standard input and its answer, JSON, written to standard output. It is how the static site's edit mode asks skein built for WebAssembly in the page (`serve.static-edit`); a method other than `GET` or `POST`, and fewer than two or more than three arguments, are refused. (Issue #282.)

%req[serve.local]
`skein serve` shall answer only requests addressed to `127.0.0.1` or `localhost` at its port, or to the host of its `--url`, and change a file only for a request that carries its own header (`x-skein`), which a page of another site cannot send without the browser asking first, which it refuses. (Issues #278, #279.)

%req[render.generated]
A fenced code block of the language `skein` in a document shall be a request for a page that Skein generates from the graph: `skein render` puts the page in its place, as Markdown and as HTML alike, and its links lead to the items from the page they are on. A request Skein cannot read is replaced by a note that says what is wrong. Removed items are never listed.

%req[render.generated.list]
`list [TYPE...] [category=C] [status=S] [profile=P] [ATTRIBUTE=V]` shall give a table of the items that pass every condition given, in the order of the items: each with a link to it, its category, its status and the first paragraph of its text. A glossary is the list of the type of terms. With `columns=C,...`, the columns are those given instead, as a matrix's are: a table of models with their assessed factors, say.

%req[render.generated.matrix]
`matrix LINKTYPE [conditions]` shall give a table of the items that the link type may point to, each with the items that link to it by that type, the ones without any shown as such, and a count of how many have one.

%req[render.generated.matrix-columns]
`matrix LINKTYPE [conditions] columns=C,... from.columns=C,...` shall give, after the item, the columns `columns` of the item pointed to and, after the items that link to it, the columns `from.columns` of each, one row per item that links to it when those are asked for. A column is `id`, `type`, `category`, `status`, `text` (the first paragraph) or an attribute; each value that is the ID of an item is a link to it, and the values of an attribute with several are joined by commas.

%req[render.generated.history]
`history [type=TYPE]` shall give, at each baseline (oldest first) and now, the number of items of each type, removed ones left out, or with `type=` of each status of that type, and the coverage of each expectation in percent (with `type=`, of the expectations of that type), as Mermaid charts and a table of the numbers; a baseline's numbers come from the files of its commit, the cited files included. (Issue #104; design sections 6 and 12.)

%req[render.generated.coverage]
`coverage [profile=P]` shall give what `skein coverage` counts, as a table, with links to the items that are not covered.

%req[render.burn]
`burndown MILESTONE [weight] [from=DATE] [to=DATE]` and `burnup ...` shall give a milestone's charts, as GitLab draws them, as `mermaid` blocks: over its days (from the first start of its work, else `from`, to its finish, else `to`; the dates of the work win, and `from` and `to` fill in only what it lacks, #351) up to today, the burndown shows what remains beside a straight guideline from the starting total to none on the last day; the burnup shows the scope and what is done. Under each, a table of the days with the scope, what is done and what remains. A milestone whose days are not known is said so.

%req[render.earned-value]
`earned-value BASELINE [tasks]` shall give the earned value of `planning.earned-value` against BASELINE (a scenario of the plan, else a baseline's tag), as of the plan's day, else today: a `mermaid` S-curve of the planned value, the earned value and the actual cost before each day from the baseline's first start to that day (each day over a month or less, else each week, and that day last), and a table of BAC, PV, EV, AC, SV, CV, SPI, CPI, EAC, ETC and VAC for the plan, each milestone and account, and with `tasks` each task. What a task earned on a past day is its share done now in step with the hours spent on it by then; one with no hours spent earned it when it finished, else by the plan's day. A name that is no baseline is said so. (#462.)

%req[render.board]
`board [TYPE...] [conditions] [by=status|assignee|milestone]` shall give a board of the work items that pass the conditions, as a table with a column for each status (the work types' statuses in their order, the tombstone left out), assignee or milestone, headed with how many cards it has, and a card for each item in its column: its ID, linked, and the first line of its text. (Design, section 10.3.)

%req[render.roadmap]
`roadmap [MILESTONE...]` shall give the milestones (those named, else every work item that work names as its milestone), in the order of their finish: each with its start (its own, else the first start of its work), its finish, how many of its work items are done of how many, as a share and a bar, and its work items, linked. (Design, section 10.3.)

%req[render.gantt]
`gantt [TYPE...] [conditions] [by=parent|assignee] [baseline=NAME] [scenario=ID|scenarios=ID,ID]` shall give the schedule of the work items that pass the conditions as a Gantt chart, a `mermaid` block drawn as `render.mermaid` says, as `skein schedule` computes it: a bar for each scheduled item, marked critical on the critical path, a milestone for work of no duration, the days that are not working days left out, in a section for each item with parts (with its parts) or, `by=assignee`, for each assignee; with `baseline=NAME`, each item's bar in the schedule stored at that baseline (a tag) drawn under its bar now, to show slippage; with `scenario=ID`, the schedule of the plan's scenario ID, and with `scenarios=A,B`, A's with each item's bar in B under it (%[planning.tj.scenario-views]). Where an item starts or ends within a working day (`planning.stored`), the chart gives times of day, and the table gives the time beside the day. Under the chart, a table of each item with its start, finish, slack and predecessors, linked, and the items that cannot be scheduled. (Design, section 10.3; times of day, #472.)

%req[control.maturity]
A controlled document's front matter may name the item it is (`item`) and the maturity it is at (`maturity`). With `[maturity]` in the configuration, giving the maturities lowest first (`order`) and the milestone the project is at (`milestone`), `skein check` shall warn of a document below the value its item has for the attribute the milestone names, of a document that gives no maturity or one outside the order, and of one that names no item there is; a value outside the order (complete, per schedule) expects nothing.

%req[control.gates]
With a gate for the milestone the project is at (`[maturity.gates.NAME]`), `skein check` shall warn when more of the items than `tbd` percent are undecided (their status is one of `[maturity] tbd`, default `tbd` and `tbr`), and when `volatility` percent or more of them were added, changed (in content) or removed since the last baseline; the items counted are those of the types that have one of those statuses, removed ones left out. `skein coverage` shall give the numbers against the gate. A share is 0 to 100. (Issue #188; the NASA Software Engineering Handbook's review checklists, topic 7.09.)

%req[render.control]
A document that gives `document` (its identifier) and `revision` in TOML front matter shall be rendered with, under its first heading of level 1, a table of its identifier, its revision and its last change (the date, the author and the commit, linked on the forge when the project names one), and at its end a change record: each baseline in which its items changed, oldest first, with its date, the message given to `skein baseline`, and how many of its items were added, changed and removed since the baseline before. A rendered item file gives the date, author and commit of its last change in its front matter. A generated `documents` page lists the controlled documents with their identifier, title, revision and last change. All of it is read from git; outside a git repository there is none.

%req[render.mermaid]
A fenced code block of the language `mermaid` shall be drawn as a diagram in the pages of `--format html` and `--format document`, by mermaid.js built into Skein (`vendor/mermaid`): a site has one copy of it, at its root, which only the pages with a diagram load; a standalone document with a diagram has it inside. Pages without a diagram are as they were. Markdown output leaves the block as it is, for a site generator to draw.

%req[render.documents]
`skein render --format document --out DIR` shall write each document and item file as one HTML file of its own, under its own path: the same page as in the site, without the navigation, with its images put in it as `data:` addresses, and with a style sheet for printing. Nothing else is written. An image outside the project's root, by `..` or by a link, is not put in: its address is left as it is (#505).

%req[render.profiles]
With `--profile NAME`, `skein render` shall render only the items of that profile, in every format. An item outside it is left out with its lines and its parts; a part is in a profile only when the item it belongs to is. A reference to an item left out is shown as its words, without a link; an item file outside it is not written; generated pages and the page of all items list only the items of the profile. A profile that does not exist is refused.

%req[render.order]
A source of item files with `order_by = "ATTRIBUTE"` shall have its files rendered in the order of that attribute's values, compared as dotted numbers part by part (`2.9` before `2.10`), and its files whose item has no value after them, by path. Without it, files are rendered by path.

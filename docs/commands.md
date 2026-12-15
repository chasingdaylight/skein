# Commands

```text
skein <command> [options]
```

Every command that works on a project finds it from the current directory: the nearest directory, here or above, that has a `.skein/`. `--root DIR` starts the search elsewhere.

| Exit status | Meaning |
| --- | --- |
| 0 | Done; the answer is on standard output. |
| 1 | The project has problems; they are on standard error, one per line, as `file:line:column: error: message`. |
| 2 | The command was not used as it must be, or there is no project. |

A command that reads other repositories (`check`, `trace`, `coverage`, `export`, `render`) reads each at the commit `.skein/network.toml` records. `--current` reads each at the commit its checkout has checked out, and `--working` reads its files as they are, committed or not. A repository given by its address is fetched into a cache; `--offline` fetches nothing and reads the cache. See [other repositories](repositories.md).

## `skein check`

Reads the configuration, the schema, every item and every citation, and reports everything that is wrong. With no problems it prints one line that counts what it read. This is the command for continuous integration.

What could not be checked, such as the items of another repository that is not at hand, is a warning: `file:line:column: warning: message`, shown with the problems. Warnings alone do not fail a check.

What it reports is listed in [writing items](writing-items.md) and [reviewing](reviewing.md).

## `skein trace ID`

Shows one item with everything around it:

```text
lex.comment  (rule, syntax, draft)
  spec/lex.md:4
  fingerprint 5f22a849198320cdad1f1067124515c1
  stage = s0

Links to:
  see lex.token (term)

Linked from:
  verifies c.comment (case)  [reviewed]
  verifies c.other (case)  [never reviewed]

Refers to: lex.token

Referred to by: c.comment

Mentioned in:
  spec/lex.md:2

Cited by:
  test  tests/comment.zig:1

Above (all it rests on): lex.token

Below (all that rests on it): c.comment, c.other
```

A link points up, from an item to what it rests on: a test to the rule it verifies, a requirement to the one it refines. So **above** an item is everything its links lead to, however many links away, and **below** it is everything that leads to it: what may need another look when the item changes.

`--json` gives the same as JSON: the item (with its text), and the IDs above and below.

When the project names its forge, `trace` also lists the bugs against the item, open and closed, with their severity: see [the forge](forge.md#bugs-and-the-requirements-they-break) (in JSON, `bugs`).

## `skein coverage`

With test results, kept in the project or given with `--results FILE`, it also says per implementation which items passed, failed or are untested: see [test results](results.md). `skein trace ID` takes `--results` too. `--gitlab-requirements FILE` also writes GitLab's requirements report: see [forges](forge.md#gitlabs-requirements).

Counts, of the items that should be linked to or cited, how many are, and lists the ones that are not. An item with [parts](writing-items.md#parts-items-inside-an-item) also counts when every one of its parts does:

```text
Coverage of example

verifies links to rule items: 2 of 4 (50%)
  syntax: 2 of 2 (100%)
  legality: 0 of 2 (0%)
  without:
    lex.c
    lex.d

test citations of rule items: 2 of 4 (50%)
  syntax: 1 of 2 (50%)
  legality: 1 of 2 (50%)
  without:
    lex.b
    lex.c
```

What should be is what the project marks `expected = true`:

- a link type (`.skein/links/`): every item of its `to` types should be pointed to by a link of that type;
- a citation set (`[[citations]]` in `.skein/config.toml`): every item of its `to` types should be cited by the set.

Removed items are not counted. `--profile NAME` counts only the items of that profile (`.skein/profiles/`), for example one stage of a language or one software class. `--json` gives the counts and the lists as JSON. `--markdown` gives them as a Markdown table with the uncovered items folded away, for the summary of a CI job (`skein coverage --markdown >> "$GITHUB_STEP_SUMMARY"`) or a comment on a pull request.

When the project names its forge, `coverage` also counts the items with open bugs against them, and names them with the bugs' numbers (in JSON, `open_bugs`): see [the forge](forge.md#bugs-and-the-requirements-they-break).

Coverage reports; it does not fail. Its exit status is 0 whatever the numbers are.

## `skein diff [REV [REV]]`

Shows which items were added, removed or changed since a commit: by default the last one (`HEAD`), compared with the files as they are. `REV` is anything git takes for a commit: a hash, a tag, a branch, `HEAD~3`. With two, the first is compared with the second and the working tree is not looked at.

```text
Changes from v0.3 to the working tree

Added (1):
  lex.new  (rule)  spec/lex.md:13

Removed (1):
  lex.gone  (rule)

Changed (2):
  lex.token  (rule)  content  spec/lex.md:5
  lex.space  (rule)  status: approved -> deprecated, attributes  spec/lex.md:8
```

The **content** of an item has changed when its fingerprint is different, so a paragraph that was only rewrapped is not listed. A change to a part is also a change to the content of the item that contains it. A different status, links, attributes or verification method are each named. An item that was given the status of a removed item counts as removed.

## `skein impact [REV]`

The same changes, and what they reach in the project as it is now:

```text
Look again at (2):
  c.token  (case)  rests on lex.token  spec/lex.md:16
  c.deep  (case)  rests on lex.token  spec/lex.md:19

Links now suspect (1):
  c.token  verifies lex.token

Cited in (1):
  tests/token.zig:1  (test)  lex.token
```

- **Look again at:** every item below an item that was removed or whose content changed, however many links away, and every item whose text refers to it.
- **Links now suspect:** the reviewed links to those items; see [reviewing](reviewing.md).
- **Cited in:** the tests and code that cite them: the tests to run again, the code to read again.

Both commands take `--json`, and `--markdown` for a summary to put in a pull request. They need git: the earlier state of the project is taken out of the repository.

## `skein export [WHAT]`

Writes the project's graph to standard output, for other tools; `xlsx` writes a file.

| `WHAT` | Gives |
| --- | --- |
| `json` (the default) | Everything as one JSON document: the item types and link types, and every item with its status, fingerprint, attributes, links both ways with their review state, references, approvals, citations and text. |
| `items` | CSV, one row per item: ID, type, category, status, verification, the item it is a part of, file, line, fingerprint, a column for each attribute, and the text. |
| `links` | CSV, one row per link: from, its type, the link type, to, its type, and the review state. A traceability matrix in its long form, ready for a pivot table. |
| `citations` | CSV, one row per citation: the citation set, file, line, the item and its type. |
| `gitlab-requirements` | CSV for GitLab's requirements or work item import, `title,description,type`: see [forges](forge.md#gitlabs-requirements). |
| `reqif` | ReqIF 1.2, for DOORS and other requirements tools: a spec object per item (its ID, category, status, verification and attributes as strings, its text as XHTML, `ReqIF.Text`), a spec relation per link, and a specification per document with the items in order and their parts under them. Identifiers come from the IDs, so a later export updates the same objects; `LAST-CHANGE` is the time of the last commit of the item's file. |
| `tjp` | In a project with a plan (`[schedule] file`), the plan in one file, as TaskJuggler reads it: macros expanded, included files inlined (a file included with a prefix under the prefix's property, its references written in full), comments and layout not kept. Otherwise, the plan as a project file [TaskJuggler](https://taskjuggler.org) reads: the project's interval and calendar, the people with their rates, working time, leaves and limits, the accounts, the work items as tasks with their sizes (a day for work with none), effort left, fixed dates, dependencies and lags (a milestone after the work that belongs to it), allocations (a team as its members, alternatives as TaskJuggler's, with the project's `select`), priorities, charges, limits and issues, the slot, and one task report; a person whose handle is no TaskJuggler ID keeps it in `Login`. Each task keeps its Skein ID in a text attribute `Skein`, which `skein import taskjuggler` reads back, so a plan exported and imported again is the same work. What TaskJuggler has no place for is said in comments at the top. |
| `xlsx` | With `--out FILE`, the plan as an Excel workbook whose dates are formulas, so that a change moves what follows it. `Tasks` has a row per work item: ID, title, mode, length in working days (calendar days where it has a span in calendar time), start and end, the start and end Skein scheduled, whether they differ, and the times of day it starts and ends where it has them. `Links` has a row per dependency: the task, what it depends on, the kind, the lag in working days and the gap in calendar days (negative for a lead), and the first day it lets the task start, by `WORKDAY.INTL` from the end (or, start to start, the start) of what it depends on: the next working day, or the same day where that work ends within it (its `Ends at`) or the task is of calendar time. `Calendar` has the holidays and days of absence, named `Holidays`, and the days of the week off, named `Weekend`. `Gantt` has a column a day, or a week for a plan of more than a quarter, filled by conditional formatting between each task's start and end, so the bars move with them. Where the plan has people, `People` has their rates and `Cost` each booking's hours at its person's rate, with the total, and `Tasks` each task's cost: change a rate or hours and the costs follow. With `--baseline NAME`, or `[schedule] baseline`, `Earned value` has the figures of earned value, as [`skein schedule --baseline`](#skein-schedule) gives them: the budget, planned and earned value and actual cost of each task, milestone, account and the plan, and the variances, indices and estimates as formulas on them. A float task whose dependencies, and its parents', are all finish to start or start to start starts on the latest day they allow and ends after its length; a float parent spans its parts; other dates are values. Each formula keeps Skein's date until the workbook is calculated, which Excel and LibreOffice do when they open it; where a task waited for its people, or for a dependency of another kind, its formula gives an earlier day than Skein's, and `Differs` says so. |

`--profile NAME` exports only the items of that profile, with their links and citations.

The output is the same for the same project, byte for byte, so an export can be kept and compared. The JSON is what `skein trace --json` gives for one item, for all of them.

## `skein render --out DIR`

Writes the documents and item files of the project as Markdown for a site generator (Quartz, MkDocs, Jekyll, Hugo), into `DIR`, each under the path it has in the project. Use it as a step before the generator runs, and point the generator at `DIR`.

A source such as

```markdown
%rule[lex.comment syntax final] A comment is not a %[lex.token]; see %[lex.space white space].
```

is written as

```markdown
<a id="lex.comment"></a>**[lex.comment](#lex.comment)** *(syntax, final)* A comment is not a [lex.token](terms.md#lex.token); see [white space](#lex.space).
```

- **Markers** become an anchor and the ID, linked to itself, so every item can be linked to and its ID can be copied from the page.
- **References** become links to the item, in the same document or another, in items and in narrative text alike.
- **Item files** get YAML front matter with the ID as the title, which site generators read, in place of the TOML front matter.
- **Everything else** is written unchanged. Only Markdown files are written; images and other files stay where the generator already finds them.

The project itself is not changed. `DIR` is created when needed and is best kept out of git.

### `--format html`: the site itself

`skein render --format html --out DIR` writes a static site that needs no site generator: each document and item file as an HTML page, with its markers as anchors and its references as links, the images beside them, a front page that lists the pages, and a page of all items with what links to each and what refers to it.

With a plan in TaskJuggler's language, its reports that have `formats` are written too, under `DIR/reports/` by their names: pages beside the documents, and their tables as CSV ([the plan](planning.md)).

Every link is relative, and the styles are inside each page, so `DIR` can be served from any address (GitHub Pages, a file share) or opened straight from disk. The pages follow the reader's light or dark setting.

### `--editions`: each baseline beside the files as they are

With `--editions`, `skein render` also renders each baseline (see `skein baseline`) as it was, into `DIR/editions/NAME/`, in the same format, and writes `DIR/editions/index.md` (or `index.html`) listing them, newest first, after the files as they are now. Readers then pick the edition that matches a release. An edition shows no test results, which are of the files now; one that cannot be rendered (its configuration was not sound then) is said so and left out.

### Generated pages

A document can ask for a page that Skein makes from the project, in a fenced code block of the language `skein`. `skein render` replaces the block with the page, in both formats; elsewhere (on GitHub, in an editor) the request shows as the code it is.

````markdown
```skein
list term
```
````

| Request | Gives |
| --- | --- |
| `list [TYPE...] [category=C] [status=S] [profile=P] [ATTRIBUTE=V]` | A table of the items that pass every condition, with category, status and first paragraph. `list term` is a glossary. With `columns=criticality,verification`, those columns instead, as for a matrix. |
| `matrix LINKTYPE [conditions]` | Each item the link type may point to, with the items that link to it; the gaps marked **none**. A traceability matrix. With `columns=text,classes` and `from.columns=status,evidence`, those columns of the item and of each item linking to it, one row per linking item: a compliance matrix. |
| `coverage [profile=P]` | The coverage table, with links to the items that are not covered. |
| `documents` | The register of documents: each document that gives its identifier, with its title, revision and last change. |
| `history [type=TYPE]` | Measurements over time, for the measurement reports a standard asks for: at each baseline and now, the items of each type (or, with `type=`, of each status of that type) and the coverage of each expectation in percent, as Mermaid charts with a table of the numbers. A baseline is read from the files of its commit. |
| `burndown MILESTONE [weight] [from=DATE] [to=DATE]`, `burnup ...` | A milestone's burndown (what remains, beside a guideline to none) or burnup (scope and done), day by day up to today, from the project as committed each day; `weight` counts estimates in place of items. The days run from the first start of the milestone's work to its finish; `from=` and `to=` give only the day the work does not. Work is done in the statuses of `[planning] done`, by default the type's last status. |
| `earned-value BASELINE [tasks]` | Earned value against a baseline (a scenario of the plan, or a baseline's tag) as of the plan's day, else today, as `skein schedule --baseline` gives it: an S-curve of the planned value, the earned value and the actual cost up to that day, and a table of BAC, PV, EV, AC, SV, CV, SPI, CPI, EAC, ETC and VAC for the plan, its milestones and accounts, and with `tasks` its tasks. |
| `board [TYPE...] [conditions] [by=status\|assignee\|milestone]` | A board of the work items: a column for each status (or assignee, or milestone), a card for each item. |
| `time [TYPE...] [conditions]` | Time spent on work items against their estimates, in hours, with who spent it: see `skein time`. |
| `bugs` | Every bug of the forge, open and closed, with its severity and the items it is against; those against none (a missing requirement) and those that name none are said: see [the forge](forge.md#bugs-and-the-requirements-they-break). |
| `journal [task=ID] [resource=ID]` | The plan's journal, by date, under the project, each task and each resource: its `journalentry` and the statuses of its time and status sheets, with a task's issue and its comments from the mirror among them ([the plan](planning.md)). |
| `roadmap [MILESTONE...]` | The milestones by finish, each with its dates, how much of its work is done, and its work. |
| `gantt [TYPE...] [conditions] [by=parent\|assignee] [baseline=NAME] [scenario=ID\|scenarios=ID,ID]` | The schedule as a Gantt chart (a Mermaid diagram): bars, milestones and the critical path, by parent or by assignee, with a baseline's bars under today's to show slippage; of one of the plan's scenarios, or of one with another's bars under it ([scenarios](planning.md)); and a table of the dates, slack and predecessors, and the cost where anyone booked has a rate. See `skein schedule`. |

### Document control

A document that names itself in TOML front matter is controlled:

```markdown
+++
document = "EX-SDP"
revision = "B"
+++

# Development plan
```

Its rendered page gets, under its title, a table with its identifier, its revision, and when it last changed, by whom and in which commit (a link to the commit when the project names its forge), and at its end a change record: each baseline (`skein baseline`) in which its items changed, with the baseline's message and how many items were added, changed and removed since the one before. A rendered item file says in its front matter when it last changed, and by whom. All of it comes from git; without git, there is none.

A request Skein cannot read becomes a note in its place, saying what is wrong.

A document may also say what item it is and how mature it is, to be held to what that item expects at the project's milestone:

```markdown
+++
document = "SW-SDP"
revision = "B"
item = "PRD-01"
maturity = "B"
+++
```

```toml
# .skein/config.toml
[maturity]
order = ["D", "P", "B", "U", "F"]   # lowest first
milestone = "pdr"                   # the attribute of the items that says what is expected now
```

`skein check` then warns of a document below its item's value of `pdr` (the npr7150.2d template gives each product's expected maturity at each review), of one with no maturity, and of one naming an item there is not.

A milestone may also have a gate, as the handbook's review checklists set them (topic 7.09; the npr7150.2d template gives them):

```toml
[maturity.gates.pdr]
tbd = 1          # at most 1% of the requirements undecided
volatility = 20  # under 20% added, changed or removed since the last baseline
```

The items counted are those of the types with an undecided status, `tbd` or `tbr` (or the statuses `[maturity] tbd` lists), removed ones left out. `skein check` warns when the milestone's gate is not met, and `skein coverage` gives the numbers. The last baseline is the newest tag `skein baseline` made.

### Diagrams

A fenced block of the language `mermaid` is drawn as a diagram in HTML (`--format html` and `--format document`), by mermaid.js, which Skein carries (`vendor/mermaid`): the site has one copy of it, which only the pages with a diagram load, and a standalone document with a diagram has it inside (about 5 MB more). Markdown output leaves the block for the site generator.

````markdown
```mermaid
graph TD
  requirement --> design --> code
```
````

### `--edit --wasm FILE`: pages that edit

With `--format html --edit --wasm FILE`, the site's pages edit the files as `skein serve`'s do, with no server: `FILE` is skein built for WebAssembly (`zig build wasm` writes `zig-out/web/skein.wasm`; each release has `skein-vVERSION-wasm32-wasi.wasm`), which runs in the page over the project's files carried in the site. See [the web interface](web.md#on-the-static-site).

### `--format document`: one file per document

`skein render --format document --out DIR` writes each document as one HTML file that stands alone, for delivery: no navigation, its images inside it, and a style sheet for printing (or saving as PDF from a browser).

### `--profile NAME`: for one profile

With `--profile NAME`, in any format, only the items of that profile (`.skein/profiles/`) are rendered: for example one stage of a language, or one software class. An item outside it is left out with its parts, references to it become plain words, and generated pages list only the profile's items.

## `skein serve [--port N]`

Serves the site `skein render --format html` writes, and edits its files from the pages ([the web interface](web.md)), on this computer while you work on the files, or for a team:

```text
$ skein serve
skein: serving calc at http://127.0.0.1:8080/ until stopped (Ctrl+C)
```

- The pages are rendered from the files as they are, committed or not, and rendered again when a file of the project changes: in an editor, by `git pull`, by another skein command. An open page loads itself again when that happens.
- By default, it answers only on this computer (127.0.0.1), with no sign-in. `--port N` picks another port.
- For a team: `--listen ADDR` on another address, with `--url URL`, the address people reach it at, and `--sign-in proxy` (a reverse proxy names the person: `--user-header`, `--email-header`, `--proxy IP`), `--sign-in forge` (the project's forge, through OAuth), or `--sign-in oidc --issuer URL` (an OpenID Connect provider). Anyone reads; changing or approving needs someone signed in. See [for a team](web.md#for-a-team).
- A save reaches git as `[serve] save` says: a pull request, a branch per change, or a commit ([how a save reaches git](web.md#how-a-save-reaches-git)).
- A configuration or schema with problems is a page that says them, until they are fixed.
- `--profile`, `--results` and the options for other repositories are those of `skein render`. It writes only what is saved from a page.

## `skein api GET|POST PATH [QUERY]`

Answers one of `skein serve`'s editing requests (`page`, `source`, `check`, `form`, `preview`, `save`, `approve`, `change`), its body read from standard input, its answer, JSON, written to standard output. It is how the static site's edit mode (`render --edit`) asks them of skein built for WebAssembly, in the page; it is not meant to be typed.

## `skein move OLD NEW`

Gives an item another ID, everywhere the old one is used, in one step:

```text
$ skein move lex.keywords lex.kw
skein: lex.keywords is now lex.kw, with 2 parts: 6 places in 3 files
```

- **What is rewritten:** the item's marker or front matter, every reference to it (`%[lex.keywords]`) in items and in narrative text, every link to it, and every citation of it in code, tests and `.skein-cites` files.
- **Parts follow:** a part whose ID continues the old ID is renamed with it (`lex.keywords.as` becomes `lex.kw.as`). A part with an ID of its own is left as it is.
- **Item files:** a file named after its ID (`SRS-012.md`) is renamed too.
- **Reviews and approvals survive:** a rename changes no content, so what was reviewed stays reviewed and what was approved stays approved, under the new IDs.
- **The old ID can stay as an alias:** with `--alias`, and by default in a project that declares an `id` (others may cite it), the old ID is written into the item's `aliases`, so a reference from another repository, an issue or a bookmark still finds the item; `check` warns there that the ID has changed. `--no-alias` leaves it out.
- **Tasks of the plan** (`[schedule] file`), with no document of their own, keep their TaskJuggler ID, so that what depends on them still does: the new ID goes into the task's attribute `Skein`, renamed where it is written or else added (the plan must declare it: `extend task { text Skein "Skein ID" }`), and links to it in other tasks' attributes (`Delivers`) are renamed. No alias is written for them.
- **Only whole IDs on the lines that name them** are replaced. `lex.token` is not touched inside `lex.token.kinds`, nor in a line of code that merely contains the same letters.

`skein move` refuses, and changes nothing, when the new ID is taken or is not a valid ID of the item's type. Look at the result with `git diff` before committing; nothing is committed for you.

## `skein baseline [NAME]`

Freezes the project as it is committed, as a git tag: a version of a specification, a delivered set of requirements.

```text
$ skein baseline v1.0 --message "As delivered to review."
skein: baseline v1.0 at 3f2a91c; share it with: git push origin v1.0
$ skein diff v1.0
```

- The tag is annotated, and its message says what the project held: its number of items and its coverage.
- It is refused while there are uncommitted changes, or while `skein check` reports problems: a baseline is a state others can build on.
- Where the plan takes values from the forge (work items tied to issues: their assignees, milestone and its due day, whether closed), they are first written to `.skein/baselines/NAME.toml` and committed, and the baseline tags that commit, so it freezes the plan as the forge had it then. An edition of the baseline (`render --editions`) reads them from there. `--offline` freezes what the forge last said.
- `skein diff` and `skein impact` compare against a baseline like any commit: what changed since v1.0, and what it reaches.
- Without a name, `skein baseline` lists the baselines, oldest first. Ordinary tags are not listed.

The tag is only made locally; push it to share it.

## `skein pin [NAME [REV]]`

Records in `.skein/network.toml` the commit of each other repository that the items are checked against: the commit `REV`, or the one its checkout has checked out. With a name, only that repository is pinned. For a repository pinned before, it says what changed there and which of the changed items this project refers to, so that someone can look at them before committing the record. It refuses a checkout with changes that are not committed, unless the commit is named. It also records the repositories reached through the members' own records, and leaves submodules to git. See [other repositories](repositories.md).

## `skein import doorstop DIR...`

Turns Doorstop documents into Skein items, where they are; see [importing](importing.md).

## `skein import csv FILE --type TYPE --to DIR`

Makes an item file in `DIR` of each row of a CSV file; see [importing](importing.md).

## `skein import reqif FILE --type TYPE --to DIR`

Makes an item file in `DIR` of each spec object of a ReqIF file, as DOORS and other requirements tools write them; see [importing](importing.md#from-a-reqif-file).

## `skein import taskjuggler FILE`

Takes a [TaskJuggler](https://taskjuggler.org) project file in the project as the project's plan: `[schedule] file` in `.skein/config.toml` names it, and Skein schedules, checks and changes work there from then on. The type of work is `--type TYPE`, else the project's one type of work, else `task`, made where it is not there. A task whose TaskJuggler ID is no ID of that type (`Design`) is given the attribute `Skein` with its ID in lowercase (`Skein "release.design"`), and the project header the declaration `extend task { text Skein "Skein ID" }` where it has none; nothing else in the files changes. A file with errors is not taken, and its errors are listed; so is what Skein does not act on yet. `--replace` takes the file in place of another plan. A file outside the project is refused: copy it, and the files it includes, in first.

## `skein import taskjuggler FILE --type TYPE --to DIR`

Makes a work item file in `DIR` of each task of a [TaskJuggler](https://taskjuggler.org) project file, and `.skein/resources.toml` of its calendar, resources and accounts (unless there is one; `--replace` writes over it and over item files). The file is read as TaskJuggler reads it, macros, included files and environment variables too: a file TaskJuggler refuses is not imported, and its errors are listed with their lines and TaskJuggler's IDs for them (every one, where TaskJuggler stops at the first), as are its warnings. A task, resource or account gives its own values, not those it inherits from its parent. A task's ID is its full ID in lowercase (`release.design`), or the Skein ID an export gave it; its parent and dependencies become links of the types whose planning role is `parent`, `follows` (or `precedes`) and `start-to-start`, made when the project has none, and the gap of its dependencies its lag. Its effort, length, milestone, start and end, priority, late scheduling, allocations with their alternatives, charge set and charges at its start and end, and limits go to the roles of `TYPE`; a type that is not there is made with an attribute for each role. A task with no size and no allocation that one end alone places comes in as a milestone, as TaskJuggler makes one. A resource is a person, with its rate (a day's), efficiency, limits, leaves and working days, and a group a team of its members; the project's working hours, holidays, currency and `balance` give the calendar, the currency and the accounts of income. The project's start and `now` become `schedule.start` and `schedule.as_of`. Of scenarios, the first is taken. What Skein has no place for (other scenarios, reports, a task's `complete`, charges per day) is listed, with where it first is and how often, not dropped silently.

## `skein import jama PROJECT --jama-type KEY --type TYPE --to DIR`

Makes an item file in `DIR` of each item of one item type of a Jama Connect project, read through Jama's REST API, with its relationships as links; see [importing](importing.md#through-jamas-rest-api).

## `skein jama [--profile NAME] [--dry-run]`

Keeps a Jama Connect project to the items, as `.skein/jama.toml` says, through Jama's REST API: creates the missing Jama items and relationships, brings back those that say otherwise, reports the rest, and keeps `.skein/jama-map.toml`; `--dry-run` says what it would do. See [the forge](forge.md#jama-connect).

## `skein gitlab-requirements [--profile NAME [--archive-outside]] [--dry-run]`

Keeps the GitLab requirements of the project (its forge is GitLab) to its items through GitLab's API: creates the missing ones, updates those that say otherwise, archives those of removed items (and, with `--archive-outside`, of items outside the profile), and keeps `.skein/gitlab-requirements.toml`, which holds requirement IIDs (`REQ-N`); `--dry-run` says what it would do. An entry of the map that names no requirement of its item is refused and left as it is; one that holds a work item IID, as Skein 0.2.1 and 0.2.2 wrote, is rewritten. See [forges](forge.md#gitlabs-requirements).

## `skein import gitlab-requirements FILE`

Records the GitLab requirement of each item, from the CSV GitLab exports of a project's requirements, in `.skein/gitlab-requirements.toml`; see [forges](forge.md#gitlabs-requirements).

## `skein review ID...` and `skein clear ID...`

Record that links have been reviewed; see [reviewing](reviewing.md). `review` takes the items whose links you looked at, `clear` the items that changed. `--all` takes every link. `review` also takes the files that cite items (`skein review tests/lex.zig`), which records their citations as reviewed, where the citation set asks for reviews.

## `skein approve ID...`

Records that someone approved these items as they are now; see [reviewing](reviewing.md). `--by NAME` says who (default: the name git has for the user), `--on DATE` when (default: today), `--as ROLE` in which role, where the type names roles. `--sign` commits the records, alone, signed with your key (`git commit -S`), for a type whose approvals must be signed ([signed approvals](reviewing.md#levels-and-signed-approvals)). `--from-pull-request N` records the approvals a merged pull request had in review.

## `skein result ID pass|fail|skip`

Records a result that a person obtained, such as a procedure of a test plan carried out by hand, in the results the project keeps, with `--note TEXT`, `--implementation NAME`, `--by` and `--on` as for `approve`. It is stale once the item or what it links to changes; see [test results](results.md).

`--evidence PATH`, given more than once, names the files that show the result, a report or a log kept in the repository, and `check` warns when one is not in the project.

## `skein init [--template NAME]... [--option NAME=VALUE]...`

Starts a project in the current directory (or `--root DIR`): `.skein/config.toml` with the project's name, taken from the directory's, and a source of documents in `docs/`. With `--template NAME`, given once or more, the configuration uses those templates, each with its options at their defaults (an option without a default is written as a comment, to be given, or given here with `--option NAME=VALUE`); its document skeletons are written under `docs/swe/`, and the standards it carries are Skein's, read from the template and never written ([templates](templates.md)). It also writes the CI workflow for a repository on GitHub, and the instructions for coding agents (`skein agents`), and ends with what is still to do to set the project up. A template Skein does not have, and a directory that is a project already, are reported and nothing is written. See [templates](templates.md).

## `skein template list`, `show`, `eject` and `documents`

`skein template list` names the templates built into Skein, each with its description. `skein template show NAME` gives a template's description, its options with their values and defaults, and its files by kind. `skein template eject NAME` writes the types, links and profiles of a template the project uses into `.skein/`, as the project's options make them, so that the project changes them freely; a file it has already is left as it is. `skein template documents` writes the document skeletons of the templates in use that are not in `docs/` yet, those brought along by options too.

## `skein new TYPE [ID]`

Starts an item of a type.

```text
$ skein new srs
requirements/SRS-013.md
$ skein new rule lex.comment.block
%rule[lex.comment.block]
```

- **Numbered types** get the next free number when no ID is given: one more than the highest in use, counting removed items, so a number is never given twice.
- **Types with IDs joined by dots** need the ID, since only the author knows what it is about.
- **Where it goes:** a type with a source of item files gets its file there, with its front matter and no text, and the path is printed; `--to DIR` picks the source when there are several. A type written in documents gets its marker printed, to start a paragraph or list entry with.
- **Work, in a project with a plan** (`[schedule] file`), is a task of the plan, and the place of the task is printed (`plan.tjp:12`). `skein new task release.notes` adds `task notes "release.notes"` at the end of the task `release`; an ID with no task above it goes after the plan's last task at the top level. Where the task's TaskJuggler ID does not give the ID back (`WP-004` is `WP_004` there), the task gets `Skein "WP-004"`, and where the project has several types of work, `Type "wp"`; the plan must declare those attributes (`extend task { text Skein "Skein ID" text Type "Type" }`). A type of work with a source of item files gets its file too, for its text.

`skein check` reports the new item as having no text until its text is written.

## `skein link FROM TYPE TO`

Adds a link of a type from one item to another:

```text
$ skein link c.one verifies lex.comment
skein: c.one verifies lex.comment
```

- **In a document**, the link goes in the item's marker: `%case[c.one verifies=lex.comment]`, or added to the values already there (`verifies=lex.token,lex.comment`).
- **In an item file**, it goes in the front matter: added to the key's list (`refines = ["SRS-001", "SRS-003"]`), or as a new key after the ID.
- **In a task of the plan** (`[schedule] file`), with no document of its own, it goes in the task's attribute of the link type: added to its targets (`Delivers "REQ-001, REQ-002"`), or as a new attribute after the task's last, the rest of the plan as it was; the plan must declare the attribute (`extend task { text Delivers "Delivers" }`).
- **Refused**, with nothing written, is anything `skein check` would report: a link type the item cannot have, a target the link cannot point to, a removed target, a link to the item itself, or one that is there already.

## `skein examples --out DIR`

Writes each tested example (see [writing items](writing-items.md#tested-examples)) to a file of its own in `DIR`, named after its ID with its language's extension, and `examples.json`, which lists for each its ID, file, language, whether it must be accepted or rejected, the items it shows, where it is written, and the messages it must give (`messages`, empty unless the type names an `example.message`):

```json
[
  {
    "id": "lex.comment.open",
    "file": "lex.comment.open.csm",
    "language": "cesium",
    "expect": "reject",
    "shows": ["lex.comment"],
    "source": "spec/lex.md",
    "line": 9
  }
]
```

Skein runs none of them: the project's test driver reads the index, compiles or runs each file, and fails when an example is not accepted or rejected as it must be.

## `skein schedule`

Schedules the work items (the tasks of the plan, `[schedule] file`, see [planning](planning.md); without a plan, the items of types with `[planning]`, see [project files](project-files.md#work-planning)) and writes the schedule to `.skein/schedule.toml`, and to the formats `[schedule] also` names. It places the work where the people assigned to it have time ([how work is placed](project-files.md#the-schedule-skeinscheduletoml)), says how many items it scheduled, how many are on the critical path and how many did not get the hours they ask, and, without a plan, writes `float` into float items that name no mode. Run it after a change to the plan, and commit what it writes: `skein check` reports a stored schedule that is not the one the items give. A plan with several scenarios has each active one scheduled, and stored beside the first ([scenarios](planning.md)).

Without a plan, `skein schedule --as-of DATE` (or `--today`) sets `[schedule] as_of` in `.skein/config.toml` and schedules as of that day: the hours logged before it with `skein time` stay where they were logged, and what is left of unfinished work is booked from that day on. It is a date in a file, so that the same files give the same schedule on any day; set it again to move the plan on. A plan says its day itself: `now` with `trackingscenario plan` in its header.

`skein schedule --baseline NAME` (or `[schedule] baseline = "NAME"`) then says the earned value as of the plan's day against a baseline: a scenario of the plan of that ID, else the tag of a baseline (`skein baseline NAME`) with the schedule stored then. For the plan, each milestone and each account it gives the budget at completion (BAC), the planned value (PV: the baseline's budget of each task by the share of its working days before the plan's day), the earned value (EV: the budget by the share done: all of finished work, else the effort done of done and left, else the hours logged of those and `remaining`, or of the estimate), the actual cost (AC: the hours logged, or a plan's bookings, at the rates of those who did them), the variances SV and CV, the indices SPI and CPI, and the forecasts EAC, ETC and VAC. They are in money where the baseline has costs (people with rates), else in hours. `--json` gives them as JSON, each task's too, in place of the rest.

## `skein migrate plan [--write] [--single-file]`

Moves a project's plan from its work items' attributes and `.skein/resources.toml` to TaskJuggler files, which Skein reads from then on. Without `--write` it lists what it would write, change and remove, and touches nothing; with it, it does that, and refuses while any of those files has changes not committed, so that `git diff` shows the whole migration and `git checkout` undoes it.

It writes `plan.tjp`, as `skein export tjp` writes the plan, including `.skein/resources.tji` (the people, holidays and accounts) and `.skein/bookings.tji` (the hours logged with `skein time` before `[schedule] as_of`, as bookings); `--single-file` puts them all in `plan.tjp`. `as_of` becomes the plan's `now`, with `trackingscenario plan`, so that it is scheduled as of that day as before; work begun or finished gets the effort its hours and its effort left say. `[schedule] file` names the plan, and `as_of`, `slot`, `start` and `select` leave `[schedule]`, the plan saying them; the types of work lose their `[planning]` roles, and the work items those attributes, keeping their text, links and status; `.skein/resources.toml` and the files of time booked are removed. Then run `skein schedule` and `skein check`: the schedule is the one the project had, but for criticalness, which is TaskJuggler's.

What it could not map is listed: hours logged on or after the plan's day, or in a plan with no day, which it did not count and which stay in `.skein/time/` (give the plan a day with `skein schedule --as-of DATE` before migrating, to have those before it booked); effort left in a plan with no day; finished work with no hours logged. A project that has a plan already, or that plans with others (`[planning] span` or `repository`), is refused.

## `skein overlay` and `skein apply`

A what-if plan is a branch whose deviations from what the forge holds are kept as an overlay, in `.skein/overlay.toml`: only the fields that differ, each with the upstream value it was based on. For work items that are issues (the planning role `issue`):

```sh
skein overlay '#12' assignees bob,carol   # in this plan, bob and carol do it
skein overlay '#12' milestone v2          # or "-" for none
skein overlay '#12' state closed
skein overlay                             # list the deviations
skein overlay '#12' state --remove        # the forge's again
```

The plan's schedule, charts and `skein load` see the issue with the overlay applied; everything else still comes from the forge. `skein check` reports a deviation whose upstream value has changed since. When the plan is adopted, `skein apply` writes the overlay to the forge (`gh`, signed in) and takes it out; a field that changed on both sides is left for a decision unless `--force`, and `--dry-run` writes nothing.

## `skein mirror`, `skein sync` and `skein publish`

`skein mirror` copies everything the forge holds of the project's repository (issues, pull and merge requests with their comments, milestones, labels) into plain text under `.skein/mirror/`, per checkout unless the configuration says `mirror = "committed"`. Offline, what the mirror says of an issue is what `check` and the views use. `skein sync` is the way back: it writes the overlay to the forge as `skein apply` does (`--dry-run`, `--force`) and refreshes the mirror. `skein publish --to KIND:OWNER/REPO [--url ADDRESS] [--dry-run]` re-creates the mirror on another forge, GitHub, GitLab or Forgejo, and records where each issue went in `.skein/forge-map.toml`. After a move, `skein rewrite-refs [--dry-run]` writes the new numbers into the references that were written with the old forge's (`[forge] formerly` names it). See [the forge](forge.md#a-full-mirror-working-offline-for-long-and-moving-between-forges).

## `skein time`

`skein time ITEM HOURS [--by NAME] [--on DATE] [--note TEXT]` logs time spent on a work item: by a person (default git's `user.name`) on a day (default today). Without a plan, it is kept in git under `.skein/time/`, one line per item, person and day, in the file of the item's document; logging the same day again adds to it. Without arguments, `skein time` sets what was spent against each work item's estimate (its estimate in days in the hours of the calendar's working day), with who spent it and the totals, and, where anyone has a rate, the cost planned (the schedule's) against the cost spent (the hours logged at the rates of those who logged them); `--json` gives the same as JSON. In a document, a `time [TYPE...] [conditions]` request gives it as a table.

Where the plan is a TaskJuggler file (`[schedule] file`), the time is TaskJuggler's: a `booking` of the person's resource (`--by` is its `Login`, else its ID) to the item's task, written into `.skein/bookings.tji` as `supplement task ID { booking RESOURCE ... }`, the note as a comment before it; the plan is given `include ".skein/bookings.tji"` (`"../.skein/bookings.tji"` from a plan in a folder) where it has none. The hours fill that day's working hours from the first not yet booked, an interval for each span worked, and a day without room for them is refused. Without arguments, it sums the plan's bookings.

## `skein journal post|take [TASK...]`

Where the plan is a TaskJuggler file and the project names a forge, `skein journal` writes the plan's journal and the comments on its tasks' issues both ways, as commands of their own: reading the journal never writes either.

- **`post`:** each entry of a task that has an `Issue` (a `journalentry`, or the `status` of a time or status sheet) becomes a comment on that issue, written as the journal view shows it: `**2027-03-03 14:00: Started** (red; by ann)`, then its summary and details. It needs the forge, so not `--offline`.
- **`take`:** each comment on such an issue, as the mirror holds it (`skein mirror` first), becomes a `journalentry` of the task, written where the task is: dated the comment's day and time (UTC, as the forge gives it), its headline the comment's first line, its summary the rest between cut marks, its `author` the resource whose `Login` (else ID) wrote the comment. A comment with `${` or `$(` is left, since TaskJuggler would read it as a macro.

Each records what it wrote in `.skein/journal.toml`, which the project commits, so that neither writes an entry or a comment twice, nor back what the other wrote; the journal view then shows such a comment only as its entry. Tasks named, by full ID or item ID, limit it to them; `--dry-run` says what would be written and writes nothing.

## `skein load`

Each person of the plan's resources (without a plan, of `.skein/resources.toml`) with the hours the schedule books them week by week (ISO weeks) and the hours they can work that week:

```text
ann (Ann Example)
  2027-W09  2027-03-01    32.0 h of  32.0 h
  2027-W10  2027-03-08    16.0 h of  40.0 h
```

The schedule books each person's time once, so nobody has more hours than they can work; work that does not get the hours it asks is what `skein check` warns of. What a person can work is their share of the calendar's hours (or their hours a week) on their working days, less holidays and absences. Work without dates books nobody until it is scheduled. A person with a rate has what the week's hours cost after them (`1280.00 EUR`). `--json` gives the same as JSON.

## `skein cost`

What the plan costs and brings in, for each account of the plan (without a plan, of `.skein/resources.toml`) in the order of its tree, month by month, with what names no account and the totals:

```text
dev (Development)
  2027-03  cost 1680.00 EUR

  web
    2027-03  cost 1280.00 EUR

sales
  2027-03  cost 0.00 EUR, revenue 5000.50 EUR

In all: cost 1680.00 EUR, revenue 5000.50 EUR, balance 3320.50 EUR
```

An account's amounts include those of the accounts under it. The cost of work is charged on the days its hours are booked, and a charge (`start_charge`, `finish_charge`) on the day the work starts or finishes: as income to an account of income, as cost to any other. See [resources](project-files.md#skeinresourcestoml-people-and-the-calendar). `--json` gives the same as JSON.

`skein level`, which proposed moving work later to relieve people, is gone since 0.3.0: `skein schedule` places the work where its people have time.

## `skein lsp`

A language server for editors, on standard input and output. It works in the Markdown documents of a project and in the code and tests that cite its items.

- **Problems as you save:** what `skein check` reports is shown on the lines it concerns, in every file of the project, and updated whenever a file is saved.
- **Go to definition:** from the ID of an item to where it is declared, whether the ID stands in a reference (`%[lex.token]`), a link (`verifies=lex.token`), a citation in a test (`// spec: lex.token`) or plain text.
- **Find references:** every place that names an item: references, links and citations.
- **Hover:** the item's type, category and status, its text and its parts.
- **Completion:** item types after `%`, IDs in references and after a citation marker, and after the ID of a marker its categories, statuses, attributes and link types, then their values.
- **Rename:** renaming an item does what `skein move` does. Save your files first; the rename is made in them, and the editor shows them again.
- **Quick fixes:** a problem whose mending Skein knows is offered as a fix: the ID an item has now in place of a former one, and the closest ID, category, status, attribute, link type or verification method in place of a misspelled one.
- **Code lenses:** above each item, its links, those it has and those that point to it, and "Trace". The commands they run (`skein.pickLinked`, `skein.trace`) are the VS Code extension's; another editor shows them as text.
- **Skein's own requests**, for an editor's views: `skein/items` (every item with its place), `skein/itemAt` (the item under a position), `skein/trace` (`{ "id": ID }`, the item's trace as HTML), `skein/coverage` (the coverage page as HTML, with how much is covered), `skein/render` (`{ "uri": URI }`, the file as `skein render` writes it, for a Markdown preview), `skein/standardText` (`{ "uri": URI }`, the text of a standard Skein provides, which the editor opens at a `skein-standard:` URI), `skein/graph` (the network of items and links, with the review state of each link), `skein/form` and `skein/saveItem` (an item form, and writing it), `skein/schedule` (the work items as scheduled, with the calendar, and the cost of each where it has one) and `skein/plan` (`{ "id": ID }` with a `start`, `finish` or `status` to write into the item) and `skein/projects` (the projects it serves). `skein/coverage` takes an optional `profile`, and `skein/saveItem` and `skein/plan` refuse to write into a document that the editor holds with changes that are not saved. Their links are `skein:item/ID` and `skein:file/PATH#LINE`.

Any editor with a Language Server Protocol client can use it. Tell the editor to start `skein lsp` for Markdown files (and for the source files that hold citations) with the project's directory as the root. For example, in Neovim:

```lua
vim.lsp.config('skein', { cmd = { 'skein', 'lsp' }, filetypes = { 'markdown' }, root_markers = { '.skein' } })
vim.lsp.enable('skein')
```

and in Helix's `languages.toml`:

```toml
[language-server.skein]
command = "skein"
args = ["lsp"]

[[language]]
name = "markdown"
language-servers = ["skein"]
```

The VS Code extension starts the server itself, and adds the item tree, the trace and coverage views and the coverage in the status bar (`editors/vscode/readme.md`).

## `skein mcp`

A Model Context Protocol server for AI agents, on standard input and output, on the project it is started in (or `--root DIR`). Its tools are Skein's commands, answering in JSON: `items` (find items by type or words), `trace`, `check`, `coverage`, `impact`, and `new`, `link`, `move` and `result`; not `approve`, since approvals are people's. An agent that speaks MCP is pointed at it with its own configuration, for example Claude Code's:

```sh
claude mcp add skein -- skein mcp
```

or a `.mcp.json` in the project:

```json
{ "mcpServers": { "skein": { "command": "skein", "args": ["mcp"] } } }
```

## `skein agents`

With it goes a list of what is still to do in setting the project up (template options not given, no citation sets or milestone, documents still the template's skeletons, templates brought along without their documents, no CI job), which `skein init` also ends with; an agent starting a project works through it. The documentation site's `llms.txt` says how an agent starts a project.

Writes what a coding agent should know of the project's Skein documents into its agent instructions: `AGENTS.md`, or `CLAUDE.md` where there is one and no `AGENTS.md`, or `--file PATH`. It says how markers and references are written, the project's item types, link types and citations, and to run `skein check` after editing. The section sits between two HTML comments, so running it again after a change to `.skein/` replaces it in place. `--skill` writes it as a skill file, `.claude/skills/skein/SKILL.md`, for agents that read skills. `skein init` writes the section too.

## `skein help`, `skein version`

The usage text, and Skein's version. `skein COMMAND --help` (or `-h`) prints that command's part of the usage and the options it takes.

## `skein completion SHELL`

Prints a script that completes Skein's command line as it is typed: the commands, a command's options, the fixed choices of an option or argument (`--format`, `result`'s outcome, `template`'s action), file names where a command takes a file, and the project's item IDs, item types, link types, profiles and template names. Completion reads the project's files only; it runs no git command and reaches no network. Load it from the shell's startup file:

| Shell | Line |
| --- | --- |
| bash (`~/.bashrc`) | `eval "$(skein completion bash)"` |
| zsh (`~/.zshrc`, after `compinit`) | `source <(skein completion zsh)` |
| fish (`~/.config/fish/config.fish`) | `skein completion fish \| source` |
| PowerShell (`$PROFILE`) | `skein completion powershell \| Out-String \| Invoke-Expression` |

## In continuous integration

A CI job needs three lines: get Skein, check, and report coverage.

```yaml
# GitHub Actions
- name: skein
  run: |
    skein check --format github
    skein coverage --markdown >> "$GITHUB_STEP_SUMMARY"
```

- **`skein check` fails the job** when the project has problems (exit status 1). With `--format github` it writes each problem and warning as an annotation, which GitHub shows on its line in the pull request; without it, as `file:line:column: error: message`. The paths are from the project's root, so the project is to be at the root of the repository.
- **`skein coverage` never fails the job:** it reports. `--markdown` puts the table in the job's summary.

On GitLab, `--format gitlab` writes a Code Quality report, which the job keeps as an artifact so that GitLab shows the problems on the merge request (the job gets Skein from a release: [Skein in GitLab CI](forge.md#skein-in-gitlab-ci) has the whole `.gitlab-ci.yml`):

```yaml
# GitLab CI
skein:
  script:
    - skein check --format gitlab > gl-code-quality-report.json
  artifacts:
    when: always
    reports:
      codequality: gl-code-quality-report.json
```

### The documents as PDFs: engineering-docs.zip

On GitHub, Skein's own action does it all: it gets Skein, checks the project, and keeps its controlled documents (those whose front matter gives `document` and `revision`) as PDFs, named after each document and its revision (`SE-PLAN-B.pdf`), with `documents.tsv` listing them and the coverage as Markdown and JSON, in `engineering-docs.zip`, an artifact of the run:

```yaml
# .github/workflows/skein.yml
jobs:
  skein:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v7
      - uses: chasingdaylight/skein@v0.3.0
        with:
          root: .        # the project's directory
```

`skein init` writes this workflow when the repository's `origin` is on GitHub. The action checks the release it downloads before it runs it (its sum, the signature of `SHA256SUMS`, and its attestation, with `tools/verify-release.sh`), and refuses one that fails. It prints with the Chrome GitHub's runners have, in Chrome's sandbox; on a runner that does not let the sandbox start, it prints without it and warns; elsewhere, `skein render --format document --controlled --out DIR` writes the same documents as HTML, for any browser to print.

To get Skein in the job, download the archive of a [release](https://github.com/chasingdaylight/skein/releases) for the runner's platform and check it against the release's `SHA256SUMS`; pin the version, so that a new Skein never changes a job by itself.

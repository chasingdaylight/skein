# The files of a project

A project is a repository with a `.skein/` directory at its root. This page describes the files in it that Skein reads so far. All of them are TOML; one file declares one thing, and a file's name is the name of what it declares. A name is lowercase letters, digits, `-` and `_`, starting with a letter. A key that Skein does not know is reported, so a misspelled key is never ignored in silence.

`skein check` reads all of this and reports every mistake with its file.

## `.skein/config.toml`

```toml
[project]
name = "example"

# Markdown documents whose paragraphs can be items
[[sources]]
path = "docs/spec"

# Markdown files that are one item each
[[sources]]
path = "docs/requirements"
kind = "items"
type = "srs"
```

| Key | Meaning |
| --- | --- |
| `project.name` | The project's name, for reports. |
| `template` | The templates the project uses: `"langspec"`, a list of names, or `[template.KEY]` tables with a `name` and options. See [templates](templates.md). |
| `project.id` | What other projects know this one by, whatever short name they give it: `"cesiumlang/cesium"`. |
| `project.standards` | A directory where Skein writes copies of the standards of the templates the project uses (`DIR/NAME/`) and reads them from, kept up to date, for the project to commit. Without it, Skein provides them without writing anything. See [templates](templates.md). |
| `project.documents` | The directory the templates' documents are written in and looked for in. Without it, `docs/swe/`, apart from any user documentation in `docs/`; a language specification may keep them with its chapters (`"spec"`). A project that gives none and still has a template's documents in `docs/`, where Skein wrote them before v0.3.0, and none of that template's in `docs/swe/`, has them used there, with a warning, until it moves them or gives `"docs"`. See [templates](templates.md). |
| `forge.kind`, `forge.repository`, `forge.url` | Where the project's issues and pull requests are: `"github"`, `"gitlab"` or `"forgejo"`, `"owner/repo"`, and a server other than the public one. See [the forge](forge.md). |
| `forge.formerly` | The forges the project was on, `["github:example/spec"]`: references with their numbers resolve through `.skein/forge-map.toml`. See [the forge](forge.md#a-full-mirror-working-offline-for-long-and-moving-between-forges). |
| `forge.mirror` | `"local"` (the default) for a full mirror that is per checkout and ignored by git, or `"committed"`. See [the forge](forge.md#a-full-mirror-working-offline-for-long-and-moving-between-forges). |
| `forge.bug_labels` | The labels of the issues that are bugs, traced to the requirements they name; `["bug"]` by default, `[]` for none. See [the forge](forge.md#bugs-and-the-requirements-they-break). |
| `forge.bot_approvals` | `true` to take approvals that bots and service accounts give in review (`skein approve --from-pull-request`); by default (`false`) they are left out and said. See [reviewing](reviewing.md#approvals-given-in-skein-serve-or-on-the-forge). |
| `results.paths` | The test results files the project keeps, or directories of them: see [test results](results.md). |
| `repositories` | The other repositories whose items this project's items refer to: see [other repositories](repositories.md). |
| `repositories.name` | The short name targets use before the colon: `compiler` in `%[compiler:lex.token]`. |
| `repositories.path` | A checkout on disk, from the project's root: `"../cesium-src"`. |
| `repositories.url` | An address git can fetch from, in place of a path. |
| `repositories.ref` | For a `url`: the branch or tag `--current` follows. |
| `repositories.site` | The address of its site, as `skein render --format html` writes it: references to its items link there. |
| `sources` | The places that hold items. |
| `sources.path` | A directory, or one Markdown file, from the project's root, with forward slashes. A source inside another holds its own files: the outer one does not read them, so a specification in `spec/` may keep its proposals in `spec/proposals/` as item files. |
| `sources.kind` | `"documents"` (the default) or `"items"`. |
| `sources.type` | For `"items"`: the item type of a file that names none. |
| `sources.order_by` | For `"items"`: the attribute whose values give the order its files are rendered in, compared as dotted numbers, such as Doorstop's `level`. Without it, by path. |
| `sources.read_only` | `true` for a source that is imported, not edited, such as an external standard: `skein move`, `link` and `new` refuse to change its files. `check` reads it as any other. |
| `citations` | The places whose files cite items in comments. |
| `citations.name` | What the citations are: `"test"`, `"code"`. Coverage counts by this name. |
| `citations.path` | A directory, from the project's root; `"."` for all of it. |
| `citations.files` | The ends of the names of the files to read: `[".zig"]`, `["_test.c"]`. |
| `citations.marker` | The text that comes before the IDs on a line: `"// spec:"`. |
| `citations.to` | The item types the citations may name; leave out for any. |
| `citations.review` | `true` to review the citations as links of a reviewed type are: one of an item that has changed since is suspect. See [reviewing](reviewing.md#reviewed-citations). |
| `citations.expected` | Every item of a `to` type should be cited by the set; coverage counts the ones that are not. |
| `planning.repository` | Without a plan (#588): the project's planning repository, one of its `repositories`: its `.skein/resources.toml` (people and calendar) is used when the project has none. |
| `planning.span` | Without a plan (#588): `true` in a planning repository: its schedule and its Gantt charts, boards, roadmap and time reports include the work of the repositories it declares, as `repository:ID`, and its work can precede theirs (`precedes=compiler:t.parse`). |
| `serve.save` | How a save from `skein serve` reaches git: `"pull-request"` (the default with a `forge`), `"branch"` (the default without one) or `"commit"`. See [the web interface](web.md#how-a-save-reaches-git). |
| `serve.branch` | The branch changes go to; by default the branch checked out when `skein serve` started. |
| `serve.approve_sign_in` | `"session"` (the default) or `"again"`: an approval that must be signed, given in `skein serve` or on the forge, needs the approver to have signed in again to give it. See [reviewing](reviewing.md#approvals-given-in-skein-serve-or-on-the-forge). |
| `serve.editors` | Who may change the project through `skein serve`, by login or e-mail; with `save = "commit"`, `check` warns of commits to the sources by anyone else (by the author's name or e-mail). See [the web interface](web.md#who-may-change-the-project). |
| `serve.maintainers` | Who may merge, propose or abandon a change in `skein serve` that someone else started, by login or e-mail. |
| `maturity.order`, `maturity.milestone`, `maturity.tbd` | The maturities a document may be at, lowest first; the milestone the project is at; the statuses that count as undecided. See [document control](commands.md#document-control). |
| `maturity.gates.NAME.tbd`, `maturity.gates.NAME.volatility` | A milestone's gate: the most of the requirements, in percent, that may be undecided, and that may have changed since the last baseline. |
| `schedule.file` | The plan's TaskJuggler file, from the project's root (`"plan.tjp"`): its tasks are the work items, its resources the people, calendar and accounts, in place of the work items' attributes and `.skein/resources.toml`. See [planning](planning.md). |
| `schedule.also` | The formats `skein schedule` writes the schedule in besides `.skein/schedule.toml`: `["json", "csv", "xlsx"]` for `.skein/schedule.json`, `.skein/schedule.csv` and `.skein/schedule.xlsx`, the workbook [`skein export xlsx`](commands.md#skein-export-what) writes, without earned value. `skein check` holds each to the schedule the items give. |
| `schedule.slot` | Without a plan (with one, its `timingresolution`): the minutes of a slot, the unit the schedule books people's time in: 5, 10, 15, 20, 30 or 60 (the default). |
| `schedule.select` | Without a plan (with one, each allocation's `select`): how the schedule picks one of alternatives (`ann\|ben`) for each slot, the first free in this order: `"least-asked"` (the default), the one whose time is least asked for; `"least-booked"` or `"most-booked"`, by the hours booked so far; `"first"`, as written; or `"random"`, by `schedule.seed`. |
| `schedule.seed` | A whole number, 0 by default: the seed of `select = "random"`, so that the same files give the same plan. |
| `schedule.as_of` | Without a plan (with one, its `now` and `trackingscenario`): a date, the day the plan is as of. Hours logged with `skein time` before it are bookings, finished work books nothing more, and what is left of unfinished work (its `remaining`, else its estimate less the hours logged) is booked from it on. `skein schedule --as-of DATE` or `--today` sets it. Without it, the log is not read. |
| `schedule.baseline` | The baseline `skein schedule` reckons earned value against: a scenario of the plan, or a baseline's tag. `--baseline NAME` gives one in its place. |
| `schedule.start` | Without a plan (with one, its start): a date, where float work that follows nothing and has no parent with a start begins. Without it, such work stays unscheduled. |

```toml
[[citations]]
name = "test"
path = "tests"
files = [".zig"]
marker = "// spec:"
to = ["rule"]
```

Directories whose names start with a dot, and `zig-out`, `zig-pkg` and `node_modules`, are never read.

## `.skein/types/<name>.toml`: an item type

```toml
description = "A software requirement"
id = "numbered"
prefix = "SRS"
digits = 3
categories = ["functional", "performance"]
statuses = ["draft", "approved", "deprecated", "removed"]
tombstone = "removed"
verification = ["test", "analysis", "inspection", "demonstration"]

[attributes.priority]
type = "string"
values = ["low", "medium", "high"]
required = true

[attributes.rationale]
normative = false
```

| Key | Meaning |
| --- | --- |
| `description` | What the type is for. |
| `id` | `"hierarchical"` (the default): IDs like `lex.comment.line`. `"numbered"`: IDs like `SRS-012`, with `prefix` and at least `digits` digits (default 3). |
| `separator` | For numbered IDs: what stands between the prefix and the number. Default `"-"`; may be empty (`REQ001`). |
| `names` | For numbered IDs: `true` allows a name in the number's place (`SRS-PURPOSE`). |
| `categories` | The categories an item of the type is one of; leave out for none. |
| `statuses` | The lifecycle. Default: draft, approved, deprecated, removed. |
| `tombstone` | The status of a removed item, whose ID stays taken. Default `"removed"`, when the statuses have it. |
| `verification` | The verification methods an item of the type may name. |
| `approval` | The statuses an item may have only while it is approved as it is: see [reviewing](reviewing.md). As a table, `[approval]` with `statuses`; `roles`, the roles that must each approve; `approvers`, who may approve (a list, or `[approval.approvers]` with a list per role); `signed`, `true` or the roles whose approvals must be signed; and `in_order`, whether the roles approve in their order. See [levels, and signed approvals](reviewing.md#levels-and-signed-approvals). |
| `example` | A table that makes the type one of tested examples: see [writing items](writing-items.md#tested-examples). |
| `example.link` | The link type an example inside an item counts as, to that item: `"shows"`. |
| `example.rejects` | The category of an example that must be rejected. Default `"rejects"`. |
| `example.message` | The string attribute that holds the messages a rejected example must give: `"error"`, written `%example[.open rejects error="unterminated string"]`. Default: none. |
| `example.extensions` | The file name extension of each language's examples: `{ cesium = ".csm" }`. Default: the language. |
| `attributes.<name>.type` | `"string"` (the default), `"integer"`, `"boolean"` or `"date"`. |
| `attributes.<name>.values` | The values a string attribute may take. |
| `attributes.<name>.required` | Whether every item of the type must have it. |
| `attributes.<name>.normative` | Whether a change to it changes the item's fingerprint. |
| `attributes.<name>.list` | Whether it holds several values: `classes=A,B,C`, or `classes = ["A", "B"]` in front matter. A profile's `where.classes = "C"` selects the items that have `C` among them. |

An empty file is a valid type: hierarchical IDs, no categories, the default statuses, no attributes.

### Work: `[planning]`

A type with a `[planning]` table is work: tasks, epics, milestones. With a plan (`schedule.file`), the plan's tasks are the items of the type, and the table holds only `done` (below): the plan says the rest, in TaskJuggler's language (see [planning](planning.md)).

Without a plan, as Skein planned before v0.3.0, the table says which of the type's attributes holds each planning role, so a project names its attributes as it likes, until `skein migrate plan` moves it to a plan ([commands](commands.md#skein-migrate-plan---write---single-file)):

```toml
# .skein/types/task.toml
[attributes.start]
type = "date"
[attributes.days]
type = "integer"
[attributes.owner]

[planning]
start = "start"
duration = "days"
assignees = "owner"
```

| Role | Attribute | Meaning |
| --- | --- | --- |
| `start`, `finish` | a date | The first and the last day of the work. |
| `duration` | an amount | A span of working days, from the first to the last, whatever its people have free; 0 for a milestone. |
| `estimate`, `remaining` | an amount | The effort expected, and still to do, in days. Work with an estimate and no duration is finished when its people have put the estimate in. `remaining` is what is left, as of the plan's day (`schedule.as_of`). |
| `lag` | an amount | Days to wait after the predecessors finish. |
| `daily`, `weekly` | an amount | The most the work takes of each of its people a day, and a week: `4h` for half of each day. |
| `mode` | `"fixed"`, `"float"` or `"late"` | Fixed work keeps the dates written for it; float work is scheduled from its predecessors and its parent; late work is placed as late as what follows it allows, in the same order as the rest, once what follows it has dates. Without it, work with a start is fixed and work without is float. |
| `issue` | a string | The issue on the forge that is this work, `#12`: see below. |
| `account` | a string | The account its cost is charged to, of the resources file (below); without it, its nearest parent's. |
| `start_charge`, `finish_charge` | a number | An amount charged to its account on its first day, and on its last: a fee, or a payment at a milestone. A string attribute takes decimals (`1250.50`). |
| `assignees`, `priority`, `milestone` | any | Who does it, how urgent it is, and what it belongs to (for a milestone's charts, the ID of the work item that is the milestone). The schedule places work of the greater `priority` first: a number from 1 to 1000, or a value of an attribute that declares its `values`, the later the more urgent; 500 without one. |

The role `issue` ties work to an issue of the forge named in `[forge]`: `issue = "issue"` in `[planning]`, and `issue=#12` in the item. The forge holds an issue's assignees, its milestone with the day it is due, and whether it is closed (GitHub; a start, a duration and effort it does not), so they are read through the adapter, not written again: an item without assignees has the issue's, one that writes others is warned of by `skein check`, a closed issue is finished work, and work with nothing else to place it finishes when its milestone is due (`source = "forge"` in the stored schedule). `--offline` uses what the forge last said.

An amount of working time is a whole number of days in an attribute of type `integer` (`effort=5`), or, in one of type `string`, a number with a unit: `30min`, `6h`, `2.5d`, `1w`. A day is the hours of the calendar's working day, and a week its working days. Effort, a duration and a lag count in slots of working time (`schedule.slot`), to the nearest slot, and a fixed item's span in whole days; `skein check` warns of an amount it rounds.

`done = ["done", "closed"]` in `[planning]` names the statuses of finished work, for burndown and burnup charts; without it, the type's last status before its tombstone.

Days are working days of the project's calendar (below); without one, every day is. `skein check` reports a finish before the start, a start, duration and finish that do not agree (from Monday 2027-03-01, 5 working days finish on Friday 2027-03-05), fixed work without a start, a loop of predecessors or of parents, and work that others follow without a known length.

### The schedule: `.skein/schedule.toml`

`skein schedule` computes the schedule and writes it to `.skein/schedule.toml`, which the project commits: tools that read the repository offline, and other scheduling tools, find every work item's dates there. Skein writes it; it is not to be edited.

```toml
[items."t.build"]
start = 2027-03-08
finish = 2027-03-10
mode = "float"
source = "computed"   # or "written" (fixed), "unscheduled"
slack = 0             # working days it can slip without moving the end
critical = true
```

A plan with several scenarios (TaskJuggler's) has the first's schedule as above, and each other active one's beside it, under `[scenarios.ID.items."t.build"]`; the JSON has them under `"scenarios"`, and the CSV a last column `scenario`.

Where work starts or ends within a working day, not at its beginning or end, `start_time` and `end_time` give the time of day (`start_time = "13:00"`): the schedule places work at times of day, and a working day runs from 9:00 for the calendar's hours.

Work with people who are listed in `.skein/resources.toml` has three more lines: `hours`, what they are booked to it (and `wanted`, when that is less than it asks); `criticalness`, how contended its path is; and `booked`, the hours of each (`booked = { "ann" = 24.0, "bob" = 8.0 }`). Where any of them has a rate, `cost` is those hours at their rates.

**How work is placed.** With a plan, as TaskJuggler places it: see [planning](planning.md). Without one, the schedule books people's time, in slots of an hour (`schedule.slot`), each slot of a person once, so that nobody is planned for more than they can work:

- **Fixed work** keeps its dates, and its people are booked on them first. With a start and an estimate only, it runs from its start until the estimate is put in.
- **Float work** starts no earlier than the slot after all its predecessors end, plus its lag in working time, so the same day when there is time left in it; with no predecessors, when its parent starts; else on `schedule.start`. A float parent with neither spans its children.
- **An estimate is effort:** the people assigned are booked slot by slot, each in the slots they have free, until it is put in, so the work of someone at half time takes twice as long, and work waits for people who are busy.
- **A duration is a span:** so many working days, whatever its people have free; they are booked in it where they can be, up to the estimate when it has one too.
- **The order:** the greater priority first, then the more contended path (it and what follows it ask the most of the people asked for most), then the order of the plan; late work among the rest, once what follows it has dates. A booking is not taken back for work placed later.
- Someone who is not listed has no limit, and work nobody is assigned takes its estimate in working days. `skein schedule` writes `float` into float items that name no mode, where the type has a mode. `skein check` reports a stored schedule that is missing or out of date, a fixed item that starts before its predecessors let it, an item outside its parent's dates, and one that finishes after its milestone (the work item its `milestone` names).

## `.skein/resources.toml`: people and the calendar

Without a plan. With one, the people, the calendar and the accounts are the plan's resources, and `skein migrate plan` moves this file into `.skein/resources.tji`.

```toml
[calendar]
workdays = ["mon", "tue", "wed", "thu", "fri"]   # the default
hours = 8                                        # of a working day; the default
holidays = [2027-12-24, 2027-12-31]

[people.ann]
name = "Ann Example"
share = 0.8                                      # of full-time work; or hours = 32, a week
absent = [2027-04-02, [2027-03-08, 2027-03-12]]  # days, and first and last days
workdays = ["mon", "tue", "wed", "thu"]          # her own week, when not the project's
limits = { day = 6, week = 24, month = 90 }      # hours booked, at most
efficiency = 1                                   # work done per hour booked; 0 for a room
rate = 80                                        # an hour; or day_rate = 640, a day

[[people.ann.periods]]                           # another week, from a day to a day
from = 2027-06-01
to = 2027-08-31
share = 0.5                                      # or hours, or workdays

[teams.web]
members = ["ann", "ben"]                         # a team stands for its members

[cost]
currency = "EUR"                                 # written after amounts
rate = 60                                        # an hour, for those who give none

[accounts.dev]
name = "Development"
[accounts.web]
parent = "dev"                                   # accounts form a tree
[accounts.sales]
revenue = true                                   # what is charged here is income
[accounts.tools]
credits = [{ on = 2027-03-01, text = "March", amount = 200 }]  # booked on its day
```

A person is named by a handle the project chooses (here `ann`), which work items give as their assignees. `skein load` shows the hours each person is booked week by week beside the hours they can work, and `skein check` warns of work whose people have fewer hours on its dates than it asks of them, and reports an assignee who is not listed. A share of full time limits the hours a day (rounded up to a slot) and a week: four fifths of 8 hours are 7 hours a day at most and 32 a week. `limits` are further ones, each in whole slots. In a period, the share, hours or working days it gives are the person's in place of their own; where periods overlap, the first written that has the day counts. An efficiency of 2 does two hours of work in each hour booked; one of 0 is for a room or a machine, which does no work but must be free: work it is assigned is done only in the hours it has free, and books it for them, and work that only such are assigned cannot be scheduled.

An assignee is a handle, a team, which stands for all its members, or alternatives written `ann|ben` (or `ann|web`), of which the schedule picks one for each slot, the first free in the order `schedule.select` gives; a team picked books each of its members who is free.

**Cost.** A rate is what an hour booked costs (`day_rate` is a day of the calendar's working hours); without one, `[cost] rate`. The cost of work is the hours booked to it at the rates of those booked: in the stored schedule, `skein load`, `skein time`'s report and the table under a Gantt chart. Work is charged to the account its `account` role names, else to its parent's; `skein cost` gives each account with what is charged to it, and to the accounts under it, month by month. An account's `credits` are amounts booked to it on their days, whatever the schedule: a subscription each month, say. A charge to an account of income (`revenue = true`, or under one) is income; the cost of work, and any other charge, is cost. `skein check` reports an account that is not there, a parent that is not there or makes a loop, and a credit without its day or its amount.

## `.skein/links/<name>.toml`: a link type

```toml
description = "A test verifies a rule"
from = ["test"]
to = ["rule"]
expected = true
```

| Key | Meaning |
| --- | --- |
| `description` | What the link means. |
| `from` | The item types a link of this kind may start at; leave out for any. |
| `to` | The item types it may point to; leave out for any. |
| `required` | Every item of a `from` type must have one. |
| `expected` | Every item of a `to` type should be pointed to by one; coverage counts the ones that are not. `expected = { where = { verification = "test" } }` expects it only of the items whose attribute (or `verification`, `category`, `status`) has that value, and `expected = { profile = "P" }` of the items of a profile. The same goes for `citations.expected`. |
| `review` | Links of this type are reviewed: see [reviewing](reviewing.md). |
| `open` | An issue or pull request a link of this type points to must be open: see [the forge](forge.md). |
| `counts_as` | A link of this type counts as one of that type, for coverage: a tailoring as good as compliance. |
| `excuses` | A link of this type excuses its target from the coverage of that type: shown as waived, counted neither way. |
| `planning.role` | What a link of this type is to the schedule: `"precedes"` (finish to start: the target starts once the item has finished), `"follows"` (the same written on the later work: the item starts once the target has finished), `"start-to-start"`, `"finish-to-finish"` and `"start-to-finish"` (written on the dependent work: it starts no earlier than the target starts, or finishes no earlier than the target finishes or starts), `"parent"` (the item is part of its target), or `"blocks"` (recorded, not scheduled). |

A standard's requirements, imported into a read-only source, are covered by the project's links to them; waivers and deviations are item types of the project's, linked to the requirement they relax:

```toml
# .skein/links/waives.toml
from = ["waiver"]
to = ["swe"]
excuses = "complies-with"   # or counts_as = "complies-with"
```

A waiver counts only while it is in force: not removed, and approved when its type asks for approval (`approval = ["approved"]`).

## `.skein/profiles/<name>.toml`: a profile

A profile is a named selection of items. An item is in it when it passes every condition given.

```toml
description = "What the first stage of the language defines"
types = ["rule"]
statuses = ["approved"]

[where]
stage = "s0"
```

| Key | Meaning |
| --- | --- |
| `description` | What the profile selects. |
| `types` | Item types; leave out for any. |
| `categories` | Categories; leave out for any. |
| `statuses` | Statuses; leave out for any. |
| `where.<attribute>` | A value, or an array of values, the attribute must have one of. |

# Tutorial: planning a project before the code

This tutorial starts a project that has no code yet: a weather station for a farm. Skein holds what the farm needs, the requirements that answer it, and the work that will meet them, with who does it and when. By the end there is a schedule with its critical path, each person's load week by week, a Gantt chart and a board in a document, and a baseline of the plan as agreed. When the code starts, it cites the same requirements, as [the other tutorial](tutorial-existing-code.md) shows.

You need the `skein` program on your `PATH` (see [getting it](index.md#getting-it)) and git. Every command below was run as shown.

## 1. Start

In a new git repository:

```sh
git init station && cd station
skein init
```

The `.skein/config.toml` it writes gives the project's name, from its directory's, and where its documents are:

```toml
# the project's name, for reports
[project]
name = "station"

# where the items are: Markdown documents whose paragraphs can be items
[[sources]]
path = "docs"
```

## 2. Needs and requirements

Two kinds of items to start with: what someone needs, and the requirements that answer it. One file in `.skein/types/` declares each:

```toml
# .skein/types/need.toml
description = "What someone needs from the station"
id = "numbered"
prefix = "NEED"
```

```toml
# .skein/types/req.toml
description = "A requirement of the station"
id = "numbered"
prefix = "REQ"
```

A link type says how they relate. Every requirement must refine a need (`required`), and every need should be refined by some requirement (`expected`, which `skein coverage` counts):

```toml
# .skein/links/refines.toml
description = "A requirement refines a need"
from = ["req"]
to = ["need"]
required = true
expected = true
```

The items are paragraphs of Markdown documents, each starting with a marker. A link is written in the marker as `refines=NEED-001`:

```markdown
# Needs

%need[NEED-001] The farm needs to know the temperature and rainfall at the field, every hour.

%need[NEED-002] The station must run unattended for a season on its battery and solar panel.
```

```markdown
# Requirements

%req[REQ-001 refines=NEED-001] The station shall measure air temperature from -30 to 50 Â°C, to 0.5 Â°C.

%req[REQ-002 refines=NEED-001] The station shall measure rainfall in steps of 0.2 mm.

%req[REQ-003 refines=NEED-001] The station shall send its measurements every hour by radio.

%req[REQ-004 refines=NEED-002] The station shall run for 180 days without a visit.
```

```text
$ skein check
skein: station: no problems (6 items of 2 types, 1 link types, 0 profiles, 0 citations)

$ skein coverage
Coverage of station

refines links to need items: 2 of 2 (100%)

$ skein trace NEED-001
NEED-001  (need, draft)
  docs/needs.md:3
  fingerprint ead79985571581bc13ca9570f93e8865

Linked from:
  refines REQ-001 (req)
  refines REQ-002 (req)
  refines REQ-003 (req)

Below (all that rests on it): REQ-001, REQ-002, REQ-003
```

A requirement without `refines=` would be a problem for `skein check`; a need that nothing refines would show in `skein coverage`. Items start as `draft`; when they are agreed, `skein approve` records who approved them (see [reviewing](reviewing.md)).

## 3. Work

The plan is a [TaskJuggler](https://taskjuggler.org) project file: the people, the calendar and the work, in TaskJuggler's language, which Skein reads, schedules and shows, and which TaskJuggler itself (`tj3`) reads too. Each task in it is a work item of the project, beside the needs and requirements.

The work is of one type of items. A type with a `[planning]` table is the type of work; its items are the plan's tasks:

```toml
# .skein/types/task.toml
description = "Work to be done"
statuses = ["todo", "doing", "done"]

[planning]
```

`delivers` ties work to the requirements it meets, and is expected of every requirement, so that a requirement with no work planned for it shows in `skein coverage`:

```toml
# .skein/links/delivers.toml
description = "The work delivers a requirement"
from = ["task"]
to = ["req"]
expected = true
```

## 4. The plan

`plan.tjp`, at the project's root:

```text
project station "Station" 2027-03-01 - 2027-09-01 {
  extend task {
    text Delivers "Delivers"
  }
}

leaves holiday "Easter Monday" 2027-04-05

resource ann "Ann Example"
resource bob "Bob Example" {
  workinghours mon - fri 9:00 - 13:00
}

task t "The station" {
  task sensors "Choose the sensors and wire a prototype" {
    Delivers "REQ-001, REQ-002"
    effort 5d
    allocate ann
  }
  task radio "Get a radio link to the farm's gateway" {
    Delivers "REQ-003"
    effort 4d
    allocate bob
  }
  task firmware "Write the firmware that measures and sends every hour" {
    Delivers "REQ-001, REQ-002, REQ-003"
    depends !sensors, !radio
    effort 10d
    allocate ann
  }
  task power "Measure the power use and size the battery and panel" {
    Delivers "REQ-004"
    depends !firmware
    effort 3d
    allocate bob
  }
  task manual "Write the manual for the farm" {
    depends !sensors
    effort 4d
    allocate ann, bob
  }
  task field "The station goes to the field" {
    depends !firmware, !power, !manual
    milestone
  }
}
```

and `.skein/config.toml` names it:

```toml
[schedule]
file = "plan.tjp"
```

- **The project** runs from March 1. Days in the plan are working days: Monday to Friday, 9:00 to 17:00, unless the plan says otherwise (`workinghours`), less the holiday.
- **The people** are resources. Bob works the mornings only.
- **The tasks** are nested, and a task's ID is its full ID in the tree: `t.sensors`, `t.radio` and so on. A task whose ID does not suit the type of work gives the work item's ID in an attribute `Skein` (`Skein "t.sensors"`), declared in `extend task`.
- **Size:** most of the work gives its size as effort. `effort 5d` is five days of work, finished when the people it is allocated to have put it in.
- **Order:** `depends !sensors` makes it start once `t.sensors` has finished. The `!` names a task of the same parent.
- **The milestone:** `t.field` takes no time.
- **Links:** an attribute named after a link type, with a capital first letter, holds the task's links: `Delivers "REQ-001, REQ-002"`.

The [TaskJuggler manual](https://taskjuggler.org/tj3/manual/) has the rest of the language; [planning](planning.md) says what Skein reads of it, and what it does not act on yet. A project that planned with its items' attributes and `.skein/resources.toml`, as Skein did before, moves to a plan with [`skein migrate plan`](commands.md#skein-migrate-plan---write---single-file).

## 5. Views of the plan

A document asks for a Gantt chart and a board with two fenced blocks of the language `skein`, which `skein render` draws in their place (on GitHub or in an editor they show as the requests they are):

````markdown
# Plan

## Schedule

```skein
gantt
```

## Board

```skein
board by=assignee
```
````

A work item of the documents with a task's ID is the task's Markdown half: `- %task[t.sensors] Choose the sensors...`, with text, links and status of its own, for work that needs more words than a task's name.

## 6. Schedule it

```text
$ skein schedule
skein: 7 work items scheduled, 3 on the critical path; wrote .skein/schedule.toml
```

The seven are the six tasks and `t`, the station as a whole. Skein places the work as TaskJuggler does, where its people have time, hour by hour from 9:00 on each working day. Ann works full time, so her five days of effort on the sensors are done in a week. Bob works the mornings, so his four days on the radio take eight working days, to 13:00 on the eighth:

```toml
[items."t.radio"]
start = 2027-03-01
finish = 2027-03-10
end_time = "13:00"
mode = "float"
source = "computed"
slack = 1
critical = false
hours = 32.0
criticalness = 3.26
booked = { "bob" = 32.0 }
```

`.skein/schedule.toml` holds every work item's dates, with the time of day where it starts or ends within a working day, its slack (how many working days it can slip without moving the end), whether it is on the critical path, and who is booked to it for how many hours. Skein writes it, the project commits it, and `skein check` reports when it is out of date with the plan.

A person's hour is booked once. The firmware and the manual both want Ann from 13:00 on March 10, when the radio link is done. The firmware is on the more contended path (its `criticalness` is the greater), so it gets her first, and starts that afternoon; the manual takes the two and a half days she has free before that, and Bob's mornings after his radio work:

```toml
[items."t.manual"]
start = 2027-03-08
finish = 2027-03-15
end_time = "13:00"
mode = "float"
source = "computed"
slack = 13
critical = false
hours = 32.0
criticalness = 1.53
booked = { "ann" = 20.0, "bob" = 12.0 }
```

So nobody is planned for more than they can work, and `skein load` shows it:

```text
$ skein check
skein: station: no problems (13 items of 3 types, 2 link types, 0 profiles, 0 citations)

$ skein load
ann (Ann Example)
  2027-W09  2027-03-01    40.0 h of  40.0 h
  2027-W10  2027-03-08    40.0 h of  40.0 h
  2027-W11  2027-03-15    40.0 h of  40.0 h
  2027-W12  2027-03-22    20.0 h of  40.0 h

bob (Bob Example)
  2027-W09  2027-03-01    20.0 h of  20.0 h
  2027-W10  2027-03-08    20.0 h of  20.0 h
  2027-W11  2027-03-15     4.0 h of  20.0 h
  2027-W12  2027-03-22     8.0 h of  20.0 h
  2027-W13  2027-03-29    16.0 h of  20.0 h
```

Work can give its size as a span instead: `length 8d` is eight working days whatever its people have free, and they are booked in it where they can be. `start 2027-03-01` fixes a task's start. To put one task ahead of another, give it a `priority` (500 unless written): the greater is placed first.

And every requirement has work that delivers it, and every need a requirement:

```text
$ skein coverage
Coverage of station

delivers links to req items: 4 of 4 (100%)

refines links to need items: 2 of 2 (100%)
```

## 7. See it, and agree on it

```text
$ skein render --format html --out site
skein: 5 pages rendered to site
```

`site/docs/plan.html` has the Gantt chart, with the critical path marked, the milestone and the holiday left out of the working days, and the board with a column for each person. `site/` is best kept out of git and built in CI (see [in continuous integration](commands.md#in-continuous-integration)). The same requests take other forms: `board` by status (`todo`, `doing`, `done`), `gantt by=assignee`, `roadmap`, and `burndown` and `burnup` of a milestone; see [generated pages](commands.md#generated-pages).

**In VS Code:** **Skein: Show Plan** (on the Items view's title bar, or the **Skein** menu) opens the same Gantt chart and a board by status. A task of the plan is changed in `plan.tjp` for now: dragging its bar or card says where it is written.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/vscode/plan-dark.png">
  <img src="img/vscode/plan-light.png" alt="The Gantt chart of the station's plan in VS Code: t.sensors and t.radio from March 1, then t.firmware, on the critical path in red.">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/vscode/board-dark.png">
  <img src="img/vscode/board-light.png" alt="The board of the station's plan in VS Code: the five tasks under Todo, with their dates and who does them.">
</picture>

When the plan is agreed, commit it and make it a baseline, which is an annotated git tag:

```text
$ git add -A && git commit -m "The station: needs, requirements and the plan"
$ skein baseline plan-1 --message "The plan as agreed."
skein: baseline plan-1 at 6495b9e; share it with: git push origin plan-1
```

Later, `skein diff plan-1` lists what changed since, and `gantt baseline=plan-1` draws the agreed bars under today's, to show what slipped.

## 8. As the work goes on

- **Progress:** a task's status moves from `todo` to `doing` to `done`, in its Markdown half's marker (`%task[t.sensors done]`) or in the task, as an attribute `Status "done"` declared in `extend task` (`text Status "Status"`); the board by status shows it.
- **Time:** `skein time t.firmware 6 --by ann` books six hours of Ann to the firmware today, in `.skein/bookings.tji`, which the plan includes; `skein time` sets what was spent against each effort. Set the plan's `now` with `trackingscenario plan` in its header, and it is scheduled from that day on, what was booked before it staying where it was.
- **Code:** when the firmware starts, its code and tests cite the requirements they implement and verify, as in [the other tutorial](tutorial-existing-code.md), and `skein coverage` counts what is tested beside what is planned.
- **Issues:** work that is an issue on GitHub or GitLab says so in an attribute `Issue "#12"`, declared in `extend task`, and its assignees, milestone and state are then read from the forge rather than written twice: see [the forge](forge.md).
- **TaskJuggler itself:** `tj3 plan.tjp` reads the same plan, and `skein export tjp` writes it in one file, its macros expanded and its included files inlined.

# Planning

A project's plan is a [TaskJuggler](https://taskjuggler.org) project file, which `[schedule] file` in `.skein/config.toml` names: the work as tasks, the people as resources, the calendar, the accounts, in TaskJuggler's language, which TaskJuggler itself (`tj3`) reads too. Skein reads it as tj3 does, schedules it as tj3 schedules it, checks it, and shows it in Gantt charts, boards, burndown charts and `skein load`. The [planning tutorial](tutorial-planning.md) builds one from nothing; the [TaskJuggler manual](https://taskjuggler.org/tj3/manual/) has the language.

```toml
# .skein/config.toml
[schedule]
file = "plan.tjp"
```

A project that planned with its items' attributes and `.skein/resources.toml`, as Skein did before v0.3.0, moves to a plan with [`skein migrate plan`](commands.md#skein-migrate-plan---write---single-file); until then it plans as before ([project files](project-files.md#work-planning)).

## The plan's files

The plan is the file `[schedule] file` names and the files it includes, with its macros, environment variables and include prefixes, as tj3 reads them. `skein check` reports what tj3 refuses as an error and what it warns of as a warning, each with tj3's ID for it (`booking_conflict`, `task_pred_before`), and every error, where tj3 stops at the first.

Skein keeps two files of its own beside the plan, which the plan includes:

- `.skein/resources.tji`: the people, holidays and accounts, where Skein writes new ones.
- `.skein/bookings.tji`: the time spent, which `skein time` books.

## Tasks are work items

Each task of the plan is a work item of the project:

- **Its ID** is its attribute `Skein`, else its full TaskJuggler ID (`t.sensors` for `task sensors` inside `task t`).
- **Its type** is its attribute `Type`, else the project's one type of work (an item type with a `[planning]` table).
- **Its status** is its attribute `Status`.
- **Its links** are attributes named after link types, with a capital first letter and `_` for `-`: `Delivers "REQ-001, REQ-002"` for `delivers`.
- **Its issue** on the forge is its attribute `Issue` (`Issue "#12"`): its assignees, milestone and state are then read from the forge ([the forge](forge.md)).
- **Its text** is the task's name.

The attributes are declared in the project header, as TaskJuggler wants every attribute of the user's own:

```text
project station "Station" 2027-03-01 - 2027-09-01 {
  extend task {
    text Skein "Skein ID"
    text Status "Status"
    text Delivers "Delivers"
  }
}
```

A work item of the documents with a task's ID is the task's Markdown half: it keeps its text, its place and its reviews, and takes the task's links and status where it has none. `skein check` reports a status or links of one type written in both halves. It warns of a work item of the documents with no task, which is not scheduled, and of a schedule attribute left in one, which belongs in its task.

## What the schedule takes

Each task is scheduled with the values TaskJuggler's keywords give it, its own and those it inherits from its parent:

- **Size:** `effort` (the effort expected), `length` (working days), `duration` (calendar time), `milestone`. A task with no size, no children and no allocation is a milestone where one end alone places it.
- **Dates:** `start` and `end`, which fix it, with their times of day; `scheduling alap`, placed as late as what follows it allows; `minstart`, `maxstart`, `minend` and `maxend`, which `skein check` warns of when the schedule passes them.
- **Order:** `depends` and `precedes`, with `onstart` and gaps (`gaplength` in working time, `gapduration` in calendar time, each dependency its own; a negative gap is a lead, Skein's extension, which tj3 cannot read: Skein warns at each, starts no work before the plan or its parent starts, and leaves leads out of `skein export tjp`); `priority` (500 unless written), then path criticalness, as TaskJuggler orders work.
- **People:** `allocate`, with alternatives, `select`, `persistent` and `mandatory`; `limits`; `shifts`.
- **Money:** `chargeset` and `charge` (`onstart` and `onend`).
- **Work done:** `booking` (with `overtime` and `sloppy`), `effortdone` and `effortleft`, and time sheets (`timesheet`): each task's `work` booked in the resource's working hours of the sheet's period, the greater `priority` first, unless the resource has bookings there already; in the tracking scenario.
- **Checks:** `fail` and `warn`, evaluated on the schedule.
- **The journal:** `journalentry` of the project, a task or a resource, with `alert`, `author`, `summary`, `details` and `flags`, and the `status` of time sheets and of status sheets (`statussheet`), dated the last day of the sheet's period. A document shows it with the request `journal [task=ID] [resource=ID]`: the entries by date under their tasks and resources, a task's issue on the forge and its comments among them when the mirror holds them (`skein mirror`). Reading it writes nothing; `skein journal post` writes the entries of tasks with an `Issue` as comments on their issues, and `skein journal take` writes the comments on those issues into the plan as entries of the tasks ([`skein journal`](commands.md#skein-journal-posttake-task)), each once.

The people, teams, calendar, rates and accounts are the plan's resources: each person named by its resource's attribute `Login` (declared with `extend resource`), else its ID; `workinghours`, `leaves`, `rate`, `efficiency` and `limits`; a group of resources a team; `account` with its `credits` (amounts booked to it on their days, whatever the schedule), `balance` and `currency` for [cost](commands.md#skein-cost).

**Time.** The slot the schedule books in is the project's `timingresolution`, else an hour. Days are working days, 9:00 to 17:00 from Monday to Friday unless `workinghours` says otherwise. The plan's start is where work starts.

**As of a day.** `now` with `trackingscenario plan` in the header projects the plan from that day: what its bookings say was done stays where it was, and nothing new is placed before it. Without `trackingscenario`, only work already begun goes on from `now`.

**Scenarios.** A plan may have several, nested in its header: `scenario plan "Plan" { scenario late "Late" }`. One under another takes its values, and a value written for it overrides them: `late:effort 5d`, or of an attribute of the plan's own that `extend` declares `scenariospecific`. A scenario with `active no` is not scheduled, nor those under it unless they say `active yes`; `trackingscenario` projects its scenario and those under it. `skein schedule` schedules each active scenario, and stores the others' schedules beside the first's; `skein check` checks each, saying of a problem only another scenario has which it is in. The views show the first scenario; `--scenario NAME` gives another to `skein trace`, `load`, `cost`, `render` and `serve`, and a Gantt chart draws any (`gantt scenario=late`) or compares two (`gantt scenarios=plan,late`). A branch in git stays a way to try another plan too.

**Reports.** `skein render` writes the plan's task, resource, account, trace and text reports that have `formats`, under `reports/` of its output by their names: `html` as pages beside the documents (Markdown files in Markdown), `csv` as tables. Their columns, `hidetask` and `hideresource`, `rolluptask` and `rollupresource`, `sorttasks` and `sortresources`, `taskroot` and `resourceroot`, `period`, `loadunit` and `timeformat` are taken, as are a column's `title`, `period`, `celltext`, colors, alignment, tooltip, width and list style; `hourly`, `weekly`, `monthly` and the other calendar columns become a column a span, `chart` a Mermaid Gantt chart under the table, and a `hideresource` written in a task report (`hidetask` in a resource report) puts the resources booked to each task under it (the tasks under each resource); an account report shows what is charged to each account, with the `balance` of its cost and revenue accounts, and a trace report adds a line of its values as of `now` to its CSV file at each render, so that the file follows them over time, its page charting each column of numbers, an `icalreport` becomes an iCalendar file of to-dos, events and journal entries for a calendar program, and an `export` a TaskJuggler file of the plan as scheduled (`.tjp`, or a `.tji` to include), with its bookings, or Microsoft Project XML (`formats mspxml`); their rich text becomes Markdown; a report put in another's text (`<[report id="overview"]>`) is shown in its place, and a report takes what the report it is in gives it, a frame's header and footer for one.

`skein schedule` writes the schedule to `.skein/schedule.toml`, as without a plan ([the schedule](project-files.md#the-schedule-skeinscheduletoml)).

## What Skein does not act on yet

`skein check` warns of each keyword of the plan that Skein reads but does not act on yet, where it is first written, with how often, and of each attribute of tasks of the user's own other than those above. Among them:

- **Reports:** a `nikureport`.
- **A time sheet's** `remaining`, `end` and `newtask`: #482.
- **A plan across repositories** (`[planning] span` and `repository`): #588.

## Commands that change the plan

Where Skein changes the plan, it changes the text where the value is written, in the file it is in, and leaves the rest byte for byte as it was.

- [`skein new TYPE ID`](commands.md#skein-new-type-id) of the type of work adds a task.
- [`skein link FROM TYPE TO`](commands.md#skein-link-from-type-to) from a task writes the link into its attribute.
- [`skein move OLD NEW`](commands.md#skein-move-old-new) of a task writes the new ID into its attribute `Skein`.
- [`skein time ITEM HOURS --by NAME`](commands.md#skein-time) books time in `.skein/bookings.tji`.
- [`skein import taskjuggler FILE`](commands.md#skein-import-taskjuggler-file) takes a TaskJuggler file as the plan.
- `skein export tjp` writes the plan in one file, its macros expanded and its included files inlined.

The VS Code extension and `skein serve` show the plan. Their forms write a task's status and links into the task, and in VS Code a drag on the Gantt chart writes its `start` and `length`; see [VS Code](vscode.md).

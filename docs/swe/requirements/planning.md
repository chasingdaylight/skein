# Planning

Work and its schedule: the plan in TaskJuggler's language, and before it, work as items with their planning attributes and the links that order them. The design is `docs/swe/design.md`, section 10; the user documentation is in `docs/project-files.md`.

## The plan in TaskJuggler's language

The plan is written in TaskJuggler's language, and Skein's scheduler gives TaskJuggler's result wherever TaskJuggler's is definite (design, section 10.6; emanspeaks, 2026-12-06, #457; tracked by #469). These requirements are laid out ahead of the work, `planned`, each with the issue that builds it; each is written out in full, with its tests, in the change that builds it. The requirements of the way Skein plans before it are marked with what replaces them, and stay until their replacement lands.

%req[planning.tj.language]
Skein shall read the whole of TaskJuggler's language as tj3 reads it: the project header, macros (with arguments, optional ones and nesting, expanded as tj3 expands them, and the predefined ones), environment variables, includes of `.tji` files with their prefixes, and every keyword with its syntax, each value traced to its source position through macros and includes; and it shall build from it the plan tj3 builds: the scenarios, and the tasks, resources, accounts, shifts and reports with the IDs tj3 gives them, their attributes inherited, set for each scenario and given again as tj3 does. What tj3 refuses is an error with tj3's ID for it, and what it warns of a warning; where tj3 stops at the first error, Skein reports every one. A construct of Skein's own is a warning wherever it is used, as are the forms Skein's exports wrote before #536 and #540, which tj3 refuses and Skein still reads (`extend` at the top level, `balance` in the project header, the attribute `skein`). (emanspeaks, 2026-12-06, #457; #471.)

%req[planning.tj.import]
`skein import taskjuggler` (%[planning.taskjuggler]) shall read its file as %[planning.tj.language] says: a file with errors is not imported, and its errors and warnings are listed with their files, lines and IDs. Of each task, resource and account, it shall take the values written for it, not those it inherits, and of the scenarios the first's, listing those of the others as not taken; each `workinghours` sets the days it names, over those the ones before set. (#471.)

%req[planning.tj.time planned]
The schedule of TaskJuggler's files shall take the project's `timingresolution` as its slot (an hour by default, or TaskJuggler's shorter default for a project `timezone` off the hour, never from the host's zone), and `effort`, `length` and `duration` as TaskJuggler's (work, working time and calendar time), with `gaplength` and `gapduration`: effort and length rounded to the nearest slot, a duration truncated, as TaskJuggler rounds. (emanspeaks, 2026-12-07. Slots at times of day are %[planning.slots], #472; the sizes and gaps come with the files, #473, and today's plans move to them by #479.)

%req[planning.tj.source planned]
The plan's TaskJuggler files (`plan.tjp` and what it includes) shall be the source of work items, resources and the calendar: each task a work item, its Skein ID in an attribute of its own and its TaskJuggler ID that ID rewritten to TaskJuggler's rules; an item of the same ID in a document its Markdown half (text, links, status), holding no schedule attribute; links, status and the forge's issue as `extend` attributes of the task; resources in `.skein/resources.tji` by default, or in one `.tjp`; and a milestone's scope everything it depends on, directly or through other tasks, stopping at another milestone, a container bringing in its children. (emanspeaks, 2026-12-06 and 2026-12-07; #473.)

%req[planning.tj.order planned]
Tasks shall be scheduled in TaskJuggler's order: by priority, then by path criticalness as TaskJuggler computes it, with tasks scheduled as late as possible in the same list, each once its end is known; ties going to the first written. (#474.)

%req[planning.tj.allocation planned]
Allocation shall be TaskJuggler's: alternatives picked for each slot unless `persistent`, `mandatory` resources, the modes of `select` (`minallocated` by default, `random` with the seed `[schedule] seed` of the configuration), shifts, and limits per allocation. (emanspeaks, 2026-12-06; #475.)

%req[planning.tj.tracking planned]
Limits shall be counted as TaskJuggler counts them, lower limits checked as its manual says; bookings shall be time that has happened; and the plan shall be tracked from `now`, which the commands that write the plan fill in with the current date and time where the plan refers to the current time as TaskJuggler does, so that committed files hold a fixed date. (emanspeaks, 2026-12-07; #476.)

%req[planning.tj.dates planned]
Fixed dates, containers, milestones and the checks after scheduling (`minstart`, `maxstart`, `minend`, `maxend`, runaway work) shall be TaskJuggler's: a container's dependencies passed to its children as each is declared, attributes inherited as TaskJuggler inherits them, and what tj3 reports after scheduling reported by `skein check`. (#477.)

%req[planning.tj.write planned]
The commands that change the plan (`skein schedule`, `skein time`, `skein apply`, `skein new` and the editors' forms) shall edit the TaskJuggler files in place, at the source position of each value, through macros and includes; a value that comes from a macro's body is not edited, and the command says so. Unsized work Skein writes is `length 1d`, not a milestone. (emanspeaks, 2026-12-06; #478.)

%req[planning.tj.migrate planned]
Skein shall migrate a project's work items and `.skein/resources.toml` to TaskJuggler files and Markdown halves, once and saying what it did, and `skein check` shall then warn of schedule attributes left in items; the documentation, tutorials and examples are rewritten for the new way. (#479.)

%req[planning.tj.editors planned]
The language server, the VS Code extension and `skein serve` shall read and edit TaskJuggler files as they do the project's Markdown: diagnostics, hover, go to definition, completion and forms for tasks and resources. (#480.)

%req[planning.tj.scenarios planned]
Skein shall schedule each of TaskJuggler's scenarios, and the plan's views shall show them. (#481.)

%req[planning.tj.reports planned]
Skein shall read TaskJuggler's reports, journal, time sheets and status sheets: reports rendered as Skein's views, the journal mapped to the forge's issues and comments, and time sheets to bookings. TaskJuggler's server is not taken. (emanspeaks, 2026-12-06; #482.)

## Work items

%req[planning.work-items]
Work shall be items with planning attributes (dates or durations, effort, assignees, priority), linked to each other and to the product items they serve, scheduled from their dependencies and from the time of the people who do them, with the critical path computed. (Design, sections 10.1 and 10.6.) To be replaced by %[planning.tj.source] (#469).

%req[planning.roles]
An item type shall be work when it has a `[planning]` table, which names the attribute that holds each planning role: `start` and `finish` (dates), `duration`, `estimate`, `remaining` and `lag` (amounts of working time, `planning.amounts`), `daily` and `weekly` (the most a task takes of each of its people, `planning.limits`), `assignees`, `priority`, `milestone`, `mode`, `issue` (the forge's issue that is the work, `planning.forge-fields`), and `account`, `start_charge` and `finish_charge` (`planning.cost`); and `done`, the statuses of finished work. Skein names no attribute itself. A role that names no attribute of the type, or one of another kind than the role takes, and a key that is neither a role nor `done`, are problems of the schema. `priority` orders the work of the schedule (`planning.order`). `remaining` is the effort still to do as of the plan's day (`planning.as-of`). (emanspeaks, 2026-11-21, on #85; 2026-12-05, #378.) To be replaced by %[planning.tj.source] (#469).

%req[planning.amounts]
The planning roles that hold an amount of working time (`duration`, `estimate`, `remaining`, `lag`, `daily`, `weekly`) shall take a whole number of days, in an attribute of type integer, or, in one of type string, a number with a unit: minutes (`30min`), hours (`6h`), days (`2.5d`) or weeks (`1w`), a day being the hours of the calendar's working day and a week its working days. An estimate, a duration and a lag count in slots of working time (`planning.slots`), to the nearest slot as TaskJuggler rounds effort and length, and at least one when there are any; a fixed item's span counts in whole working days, a day begun counted whole; and a task's limit in whole slots, a slot begun not counted. `skein check` warns of each amount so rounded, and reports a value that is no amount. Weights of burndown charts, which have no calendar, count a day as 8 hours and a week as 5 days. (Design, section 10.6; #383; to the nearest slot, #472.)

%req[planning.link-roles]
A link type shall take part in the schedule by its `[planning] role`: `precedes` (finish to start: the target starts once the item has finished, plus the target's lag), `follows` (the same, written on the later work: the item starts once the target has finished, plus the item's lag), `start-to-start` (the item starts no earlier than the target starts), `finish-to-finish` (the item finishes no earlier than the target finishes), `start-to-finish` (the item finishes no earlier than the target starts), `parent` (the item is part of its target), or `blocks` (recorded, not scheduled). Any other role is a problem of the schema.

%req[planning.modes]
A work item shall be scheduled in one of three modes, the value of its `mode` attribute: `fixed`, which keeps the dates written for it; `float`, which is scheduled from its predecessors and its parent; or `late`, scheduled as late as possible (`planning.late`). Without the attribute, an item with a start is fixed and one without is float. To be replaced by %[planning.tj.dates] and %[planning.tj.order] (#469).

%req[planning.checks]
`skein check` shall report, for work items: a value of the mode that is none of `fixed`, `float` and `late`; a fixed item without a start; a finish before the start; a start, duration and finish that do not agree (the finish is the last of as many working days as the duration, from the start); a loop of predecessors or of parents; a work item that others follow and whose length is not known (no duration, no estimate, nor a start and a finish); and a link of a planning role that schedules (`precedes`, `follows`, `start-to-start`, `finish-to-finish`, `start-to-finish` or `parent`; `planning.link-roles`) to an item that is not work.

## The schedule

%req[planning.schedule]
`skein schedule` shall schedule the work items. A fixed item keeps the dates written for it. A float item starts no earlier than the slot after all its predecessors have ended, plus its lag in working time, the same day when there is time left in it; with no predecessors, when its parent starts, when the parent has dates of its own (fixed, or from its predecessors); else, when it is no parent itself, on the plan's start, `[schedule] start = DATE` in the configuration, when there is one. From there its size and its people place it (`planning.sizes`, `planning.booking`). A float parent with neither predecessors nor a parent's start spans its children. A float item with nothing to schedule it from, or whose people have no room for it, stays unscheduled, which `check` warns of. `skein schedule` writes `float` into each float item that names no mode, where its type has a mode, so that from then on every item gives its mode. `skein level`, which proposed moves to relieve people before the schedule booked their time, is gone: it is refused, with what took its place. (emanspeaks, 2026-11-21, on #85; 2026-12-05, #378, #382; times of day, 2026-12-07, #472.)

%req[planning.slots]
The schedule shall place work at times of day, where the people assigned to it have time, counting time in slots of working time: `[schedule] slot = MINUTES` in the configuration, 5, 10, 15, 20, 30 or 60, an hour by default, as TaskJuggler's `timingresolution`. A working day of the calendar runs from 9:00 for its `hours`, as `skein export tjp` writes it, so that tj3 agrees; a person's, from 9:00 for their capacity that day (`planning.capacity`). Time is counted in the plan's local wall-clock time: the host's time zone changes nothing. Items keep dates; the stored schedule and the views give the time of day where work starts or ends within a working day (`planning.stored`). (Design, section 10.6; emanspeaks, 2026-12-05, #378, #382; times of day, 2026-12-07, #457, #472.)

%req[planning.sizes]
The size of float work shall place it. Work with an **estimate** and assignees is effort: from the moment it may start, its assignees are booked slot by slot, in each slot every one of them who is free, until the estimate is put in; it starts in the first slot booked and ends with the last. Work with a **duration** is a span of that much working time of the calendar from the moment it may start, and its assignees who are listed are booked in it in every slot they have free; with an estimate too, up to the estimate. Work with an estimate and nobody assigned takes its estimate in working time; work with neither takes one day; a duration of 0 is a milestone, at the moment it may start. An assignee who is not among the people has no limit: they put in the calendar's working day on each working day, and are not booked. Fixed work is a span, from its start to its finish as written or as its duration gives it, booked in the same way; with a start and an estimate and neither a finish nor a duration, it is effort from its start, and ends when the estimate is put in. Work that other work is part of books nobody: its parts are the work.

%req[planning.booking]
Each person shall have each slot once: what one task books is not free for another, so the schedule plans nobody for more than they can work. Work with dates of its own (fixed, or due on the forge) is booked first, in the order of the plan, on its dates; then float work, one item at a time (`planning.order`). No booking is taken back for work placed later: the schedule is a heuristic that gives the same plan from the same files every time. Work whose people have no room for its effort within 1830 days stays unscheduled.

%req[planning.order]
Float work shall be placed in this order, each time the first in it whose start is known: the greater **priority** first; among equals, the more contended path first; then the order of the plan. The priority is the value of the `priority` role: a number from 1 to 1000; or, of an attribute that declares its values, the place of the value among them, the later the more urgent; 500 for work that names none. A person's criticalness is the effort asked of them (the estimates of the work they are assigned, shared among its assignees) against the hours they can work in the span of the plan; a task's is its estimate in days times the mean criticalness of its people who are listed; and a path's, the `criticalness` of the stored schedule, is the largest sum of that along a chain of predecessors and successors through the task.

%req[planning.capacity]
What a person can be booked shall be limited by the day and by the week: a day to their capacity that day (their share of the calendar's hours, or their hours a week over their working days), rounded up to a whole slot, and a week to their capacity of its days, to the nearest slot; nothing on a day they do not work, a holiday or a day they are absent.

%req[planning.limits]
A person in the resources file shall be able to have `limits`: the most hours booked a day, a week and a month, each counted in whole slots, besides those their share or hours give. They shall be able to have periods (`[[people.HANDLE.periods]]`, with `from` and `to`, both days counted) in which a share, hours a week or working days other than their own are theirs; where periods overlap, the first written that has the day counts. A person shall be able to have an `efficiency`, 1 by default: the work done in each hour booked, so that effort is put in sooner or later than the hours booked. A person of efficiency 0 does no work but must be free: work they are assigned is done on a day only in as many slots as each of them has free, for which they are booked, and work that only such people are assigned cannot be scheduled, which `check` warns of. A task shall be able to limit what it takes of each of its people with the roles `daily` and `weekly`. A limit, a period or an efficiency that is not well formed is a problem of the resources file. (Design, section 10.6; #384.)

%req[planning.critical-path]
The schedule shall give each scheduled item its slack, the working time it can end later before an item after it or the end of the plan moves, in working days to the nearest, at least one when it has any; and mark as critical the items without slack: the critical path.

%req[planning.as-of]
The plan shall be able to be as of a day, `[schedule] as_of = DATE` in the configuration, which `skein schedule --as-of DATE` and `skein schedule --today` set: a date in a file, so that the same files give the same schedule on any day. Without it, the hours logged are not read, and the work is scheduled from scratch. With it, the hours logged with `skein time` on days before it are bookings on those days, of those who logged them who are among the people (the hours of others count, and book nobody), and nothing new is booked before it. A work item that is finished keeps what was logged and books nothing more: its dates are its first and last day logged, else as computed. Of unfinished work with an estimate, what is left, its `remaining`, else its estimate less the hours logged, is booked from that day on; it starts on its first day logged. `skein check` warns of unfinished work whose dates end before that day, and of hours logged beyond an estimate. (Design, section 10.6; #386.)

%req[planning.late]
Work of the mode `late` shall be placed after all other work, with the time that work left, each once the late work that follows it is placed, in the order of `planning.order`. It ends by the moment the first of what follows it starts, less that one's lag in working time; with nothing after it, by the end of its written finish day, else of its issue's due day, else by the end of the plan; at the end of a working slot. Its effort is booked slot by slot backward from there until it is put in, and a span ends there; it starts no earlier than its predecessors that are not late, what it starts with, and the plan's day allow, and when its effort does not fit, it stays unscheduled, which `check` warns of, naming the late work of lower priority that was placed before it and took its people's time. Work that is not late gets no start from a late predecessor: the late work is placed before it. A late parent spans its children, as a float one does. The other dependencies (`planning.link-roles`) shall set no earlier day: float work starts no earlier than what it starts with; effort finishes no earlier than what it finishes with, waiting when it is put in sooner, and a span moves later, whole, to finish with it; `check` reports fixed work that breaks one. (Design, section 10.6; #387; in moments, #472.) To be replaced by %[planning.tj.order] (#469).

%req[planning.stored]
`skein schedule` shall write the schedule to `.skein/schedule.toml`, a file the project commits and the one source of the schedule offline: every work item with its start and finish days, the time of day it starts (`start_time`) and ends (`end_time`) where that is within a working day, not at its beginning or end (`planning.slots`), its mode, where its dates come from (`written`, `computed`, `forge`, or `unscheduled`), its slack and whether it is critical; and, for work with people who are listed, the `hours` they are booked to it, the hours `wanted` when it got fewer, its `criticalness` when it has any, who is `booked` for how many hours, and the hours `logged` before the plan's day (`planning.as-of`); and its `cost`, where anyone booked to it has a rate (`planning.cost`). `[schedule] also = ["json", "csv"]` in the configuration writes `.skein/schedule.json` and `.skein/schedule.csv` beside it, from the same schedule, for tools that read those; Skein reads only the TOML. (emanspeaks, 2026-11-21, on #85; times of day, #472.)

%req[planning.schedule-checks]
`skein check` shall report a fixed item that starts before its predecessors let it, an item that runs outside its parent's dates (a parent that spans its children excepted), an item that finishes after its milestone (the work item its milestone names), and a stored schedule, in any of its formats, that is missing or not the one the work items give now.

## Projects of several repositories

%req[planning.repository]
A project may name its planning repository, `[planning] repository = "NAME"`, one of its `[[repositories]]`. When the project has no `.skein/resources.toml` of its own, the people and the calendar of that repository's file, as read at the commit of the network's state, are the project's, so that people and calendars are kept once. A name that is no declared repository is a problem of the configuration. (Design, section 10.5.)

%req[planning.span]
A planning repository, `[planning] span = true`, shall schedule and show the work of the repositories it declares (that can be read) with its own: each of theirs is known as `repository:ID`, and a link of its own work of a type whose planning role is `precedes` or `parent` to such an item (`precedes=compiler:t.parse`) orders work across repositories. `skein schedule` stores the whole schedule in its `.skein/schedule.toml` and writes nothing into the other repositories; Gantt charts, boards, the roadmap and time reports show their work, named but not linked; `check` reports the plan's own work, and what is wrong with another repository's is for its own `check`. Burndown and burnup history is read from this repository only. (Design, section 10.5.)

## Time spent

%req[planning.time]
`skein time ITEM HOURS [--by NAME] [--on DATE] [--note TEXT]` shall log hours spent on a work item by a person on a day (by default git's user name and today), written to `.skein/time/` as one sorted line per item, person and day, in the file of the item's document, so that branches conflict only where they log the same day; hours logged for a day that already has some are added to them, rounded to hundredths. It refuses an item that is no work item or is in a read-only source, hours that are not more than 0, and a day that would have more than 24. `skein check` reports time of an item that is no work item and hours outside those bounds. (Design, section 10.1; emanspeaks, 2026-11-21.)

%req[planning.time-report]
`skein time` without arguments (also `--json`) shall set, for each work item that has an estimate or time spent, the estimate in hours (its estimate in days times the hours of the calendar's working day) against what was spent, the difference and who spent it, with the totals (`--json` gives the figures of each item, without the difference and the totals); and `time [TYPE...] [conditions]` in a document gives the same as a table.

## Issues on the forge

%req[planning.forge]
What a forge holds about an issue shall stay there and be read through the adapter; `.skein/` holds only what the forge lacks. A what-if plan is a branch whose deviations from the forge are kept as an overlay, and a full mirror is an option. (Design, section 10.4.) Built: the planning fields of issues, from the adapter of each forge (GitHub, GitLab, Forgejo) (`planning.forge-fields`) and overlays and `skein apply` (`planning.overlay`, `planning.apply`); and the full mirror (`forge.mirror`, `forge.sync`).

%req[planning.forge-fields]
A work item whose type has the planning role `issue` and whose `issue` attribute names an issue (`#12`, `owner/repo#12`) of the forge in `[forge]` shall take from the forge what the forge holds, as the adapter declares it; for GitHub, as for the others, they are the issue's assignees, its milestone with the day it is due, and whether it is closed (not a start, a duration or effort, which stay in the item). An assignee or milestone the item does not write is the issue's; assignees the item writes that differ from the issue's are a warning of `skein check`; a closed issue is finished work (burndown, roadmap); and work with nothing else to place it, whose issue's milestone is due, finishes on that day and starts as many working days before as it lasts (source `forge` in the stored schedule). The forge is asked unless `--offline`; what it last said is kept and used when it cannot be reached, and the stored schedule is not compared while an issue cannot be learned. (Design, section 10.4; emanspeaks, 2026-11-21, on #85.)

## What-if plans

%req[planning.overlay]
A branch of the plan shall be able to deviate from what the forge holds without changing it: `skein overlay ISSUE FIELD VALUE` records, in `.skein/overlay.toml`, as one sorted line per issue and field, the fields where the plan differs (`assignees`, `milestone`, `state`), each with the upstream value it was based on (what the forge says when it is made; empty for no assignee or milestone, which is typed as `-`), and `--remove` takes one out; `skein overlay` alone lists them. A value the forge says already is no deviation. The plan's views and schedule see the issue with the overlay applied, everything else still coming from the forge, and `skein check` reports a deviation whose upstream value has since changed (as a merge reports a conflict) and one of an issue no work item is. (Design, section 10.4; emanspeaks, 2026-11-21.)

%req[planning.apply]
`skein apply` shall write the overlay to the forge, through the adapter (the forge's program, `gh` or `glab`, signed in, else over HTTPS with its token: `forge.write.fallback`), and take what was written out of the overlay, deleting its file when it is empty. A field that changed on both sides, the forge's value now not being the one the deviation was based on, is not written and stays in the overlay, with the exit status of a problem, unless `--force`; one the forge already says is taken out; `--dry-run` says what would be written and writes nothing; a write the forge refuses leaves its deviations in the overlay, with its reason. It is not available with `--offline`.

## Progress

%req[planning.views]
Skein shall draw Gantt charts, burndown and burnup charts, boards and a roadmap, as static pages: `render.gantt`, `render.burn`, `render.board` and `render.roadmap` in `docs/swe/requirements/views.md`. (Design, section 10.3.)

%req[planning.burn]
Skein shall count, for a milestone (the work item a work item's `milestone` role names) and each day of a span, the work in it (its scope) and the work done: in items, or in weight (an item's estimate, else its duration). Work is done when its status is one of `[planning] done` of its type, by default the type's last status before its tombstone. Each past day is the project as committed at the end of that day on the first-parent history of the checkout; today is the files as they are, with what the forge says (closed issues, a forge milestone's due day), which past days do not have; so work added to or taken out of the milestone is a change of scope, and nothing is recorded by hand. (Design, section 10.3; emanspeaks, 2026-11-21.)

## Resources

%req[planning.resources]
Skein shall hold people's capacities and calendars, book their time to the work they are assigned, show their load, and report the work that does not get the hours it asks. (Design, sections 10.2 and 10.6.) To be replaced by %[planning.tj.source] (#469).

%req[planning.people]
The people who do the work shall be listed in `.skein/resources.toml`, each under a handle the project chooses (`[people.ann]`), with a name, a capacity (a `share` of full-time work, or `hours` a week, not both), the days of the week they work when not the project's, and the days they are `absent` (dates, and `[first, last]` pairs). A work item's assignees are handles, teams or alternatives (`planning.alternatives`); a handle that is not listed is a problem `check` reports. To be replaced by %[planning.tj.source] (#469).

%req[planning.alternatives]
The resources file shall be able to list teams (`[teams.NAME] members = [...]`); a team as an assignee stands for all its members, each of whom works on the task. An assignee shall be able to be written as alternatives (`ann|ben`), of which the schedule picks one the first time it books the task, and keeps them for it; a team among alternatives stands for each of its members as one, and nobody is picked twice for one task. How one is picked is `[schedule] select`: `least-asked` (the default), the one whose time is least asked for against the time they have, what is asked of alternatives being shared among them; `least-booked` and `most-booked`, by the hours booked so far; or `first`, the first written. Ties go to the first written, and one who is not among the people is picked only when nobody else is left. A team named as a person, a member or an alternative who is not among the people, and a value of `select` that is none of these, are problems `check` reports. (Design, section 10.6; #385.)

%req[planning.calendar]
The project's calendar shall be the `[calendar]` of the resources file: its working days of the week (`workdays`, default Monday to Friday), the `hours` of a working day (default 8), and its `holidays`. Durations count working days of it. A project without a calendar counts every day. To be replaced by %[planning.tj.source] and %[planning.tj.time] (#469).

%req[planning.load]
`skein load` shall show each person's load week by week (ISO weeks): the hours the schedule books them (`planning.booking`), beside the hours they can work that week by their capacity, their working days, the holidays and their absences; with `--json`, as JSON. Work without dates books nobody until it is scheduled.

%req[planning.overallocation]
Nobody shall be booked more hours than they can work (`planning.capacity`). `skein check` shall warn of each work item whose people have fewer hours for it on its dates than it asks of them, with both and with who is booked, in the order of the plan: for work with an estimate and a duration or written dates, its estimate; for work with a duration or written dates only, all the time its people who are listed could work in them.

%req[planning.cost]
A person shall be able to have a rate, `rate` an hour or `day_rate` a day of the calendar's working hours, not both, and the resources file a default rate and a currency (`[cost] rate`, `currency`). The cost of a work item is the hours booked to it at the rates of those booked: in the stored schedule (`cost`, also in its JSON and CSV), beside each week of `skein load`, in `skein time`'s report as planned (the schedule's) against spent (the hours logged at the rates of those who logged them, by handle), in the table under a Gantt chart, and in the editor's plan. The resources file shall be able to hold a tree of accounts (`[accounts.KEY]`, with a `name`, a `parent`, and `revenue = true` for an account of income, as is every account under one); a work item is charged to the account its `account` role names, else to its nearest parent's, and may charge a fixed amount on its first day and on its last (`start_charge`, `finish_charge`). `skein cost` (also `--json`) shall give each account, in the order of the tree, with what is charged to it and to the accounts under it month by month, and what names no account: the cost of work on the days it is booked, and charges on their days, as income when the account is of income and as cost otherwise; and the totals, with the balance. An account that is not there, a parent that is not there or is among its own parents, and a charge that is no number are problems `check` reports. (Design, section 10.6; #388.)

%req[planning.taskjuggler]
`skein import taskjuggler FILE --type TYPE --to DIR` shall read a TaskJuggler project file, with its macros and the files it includes, into a work item file of TYPE in DIR for each task and `.skein/resources.toml`, and `skein export tjp` shall write the plan as a project file TaskJuggler reads, so that a plan exported and imported again is the same work. A task's ID is its full ID in lowercase, or the Skein ID the export kept in its text attribute `Skein` (`skein` in exports before #536); its parent and its dependencies are links of the project's link types of the roles `parent`, `follows` or `precedes`, and `start-to-start` (a dependency on a task's start), made when there are none, and the gap of its dependencies its lag. Effort, length, milestones, fixed starts and ends, priority, late scheduling, allocations with their alternatives, the account and charges at the start and the end, and a task's limits go to the planning roles; a TYPE that is not there is made with an attribute for each. Resources are people with their rate, efficiency, limits, leaves and working days, and groups teams of their members; the project's working hours, holidays, currency, `balance` (its account of income), start and `now` give the calendar, the cost, the accounts, `schedule.start` and `schedule.as_of`. Of scenarios, the first is taken. What Skein has no place for is listed, where it first is and how often, not dropped silently. The export writes the project's interval, calendar and currency, the people (a share of full time or hours a week as shorter working days), the accounts, the tasks in the tree their parents make, with their sizes, fixed dates, dependencies, allocations (a team as its members), priorities, charges and limits, and one task report, and says in comments what TaskJuggler has no place for. (Design, section 10.6; #389.) To be replaced by %[planning.tj.language], %[planning.tj.source] and %[planning.tj.migrate] (#469).

%req[planning.level removed]

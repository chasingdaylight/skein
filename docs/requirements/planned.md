# What is to come

What `docs/design.md` commits Skein to and the code does not do yet, in the order of the design's phases. These are coarse on purpose: each becomes requirements of its own, with tests, when its phase is built. A requirement for something not built yet is written here, marked `planned`, with the issue that is to build it. What was built keeps its marker, removed, as IDs are never used again.

## Rendering and results

%req[render.site removed]

## Editing

%req[edit.commands removed]

%req[edit.lsp removed]

## Scheduling by availability

The design is `docs/design.md`, section 10.6 (emanspeaks, 2026-12-05, #378).

%req[planning.slots planned]
The schedule shall place work where the people assigned to it have time: in slots of working time, each person's slot booked to one task, fixed work first and then float work by priority, by how contended its path is, and by the order of the plan, in place of the schedule by durations and of `skein level`. (#382.)

%req[planning.amounts planned]
The planning roles that hold an amount of time shall take a whole number of days or a number with a unit: minutes, hours, days, weeks. (#383.)

%req[planning.limits planned]
A person shall be able to have limits on the hours booked a day, a week and a month, periods in which their week is another one, and an efficiency; and a task a limit on the hours it takes of each of its people. (#384.)

%req[planning.alternatives planned]
An assignee shall be able to be written as alternatives, of which the schedule picks one, and as a team, which stands for its members. (#385.)

%req[planning.as-of planned]
Work that has begun shall be scheduled from the day the plan is as of, a date the project's files give: the hours logged stay, and what is left is booked from that day on. (#386.)

%req[planning.late planned]
Work shall be able to be scheduled as late as possible, and to depend on other work start to start, finish to finish and start to finish. (#387.)

%req[planning.cost planned]
A person shall be able to have a rate, the schedule and the reports shall give the cost of work from the hours booked, and work shall be able to be charged to accounts. (#388.)

%req[planning.taskjuggler planned]
Skein shall read TaskJuggler's project files into work items and resources, and write a plan as one. (#389.)

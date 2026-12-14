//! The keywords of time sheets and status sheets, from the syntax
//! TaskJuggler's manual gives each (#471)

const Keyword = @import("Keyword.zig");
const P = @import("Part.zig");

const id = P.id;
const string = P.string;
const list = P.list;
const block = P.block;
const date = P.date;

const interval4: P.Part = .{ .interval = .end_optional };

pub const timesheet: Keyword = .{ .word = "timesheet", .parts = &.{ id("resource"), interval4, P.required(.timesheet) } };
pub const newtask: Keyword = .{ .word = "newtask", .parts = &.{ .{ .absolute_id = "task" }, string("STRING"), P.required(.timesheet_task) } };
pub const task_timesheet: Keyword = .{ .word = "task", .id = "task.timesheet", .parts = &.{ .{ .absolute_id = "task" }, P.required(.timesheet_task) } };
pub const shift_timesheet: Keyword = .{ .word = "shift", .id = "shift.timesheet", .parts = &.{id("shift")} };
pub const status_timesheet: Keyword = .{ .word = "status", .id = "status.timesheet", .parts = &.{ id("alert level"), string("STRING"), block(.timesheet_status) } };
pub const end_timesheet: Keyword = .{ .word = "end", .id = "end.timesheet", .parts = &.{date} };
pub const priority_timesheet: Keyword = .{ .word = "priority", .id = "priority.timesheet", .parts = &.{.{ .integer = "INTEGER" }} };
pub const remaining: Keyword = .{ .word = "remaining", .parts = &.{P.duration} };
pub const work: Keyword = .{ .word = "work", .parts = &.{.{ .duration = &.{ "%", "min", "h", "d" } }} };
pub const flags_timesheet: Keyword = .{ .word = "flags", .id = "flags.timesheet", .list = true, .parts = &.{list(&.{id("ID")})} };

pub const statussheet: Keyword = .{ .word = "statussheet", .parts = &.{ id("reporter"), interval4, block(.statussheet) } };
pub const task_statussheet: Keyword = .{ .word = "task", .id = "task.statussheet", .parts = &.{ .{ .absolute_id = "task" }, block(.statussheet_task) } };
pub const status_statussheet: Keyword = .{ .word = "status", .id = "status.statussheet", .parts = &.{ id("alert level"), string("STRING"), block(.statussheet_status) } };
pub const flags_statussheet: Keyword = .{ .word = "flags", .id = "flags.statussheet", .list = true, .parts = &.{list(&.{id("ID")})} };

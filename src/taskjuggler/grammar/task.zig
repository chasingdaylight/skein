//! The keywords of tasks, their allocations, dependencies, bookings and
//! limits, from the syntax TaskJuggler's manual gives each (#471)

// cspell:ignore onend

const Keyword = @import("Keyword.zig");
const P = @import("Part.zig");
const project = @import("project.zig");

const id = P.id;
const string = P.string;
const optional = P.optional;
const list = P.list;
const block = P.block;
const word = P.word;
const date = P.date;
const duration = P.duration;

const interval1: P.Part = .{ .interval = .end_required };
const shift_list: P.Part = list(&.{ id("shift"), optional(&.{interval1}) });
const number: P.Part = .{ .number = "value" };

pub const task: Keyword = .{ .word = "task", .parts = project.header ++ &[_]P.Part{block(.task)} };

pub const adopt: Keyword = .{ .word = "adopt", .id = "adopt.task", .list = true, .parts = &.{P.set(&.{.{ .absolute_id = "task" }})} };
pub const allocate: Keyword = .{ .word = "allocate", .list = true, .parts = &.{list(&.{ id("resource"), block(.allocate) })} };
pub const booking_task: Keyword = .{ .word = "booking", .id = "booking.task", .list = true, .parts = &.{ id("resource"), P.set(&.{.{ .interval = .end_optional }}), block(.booking) } };
pub const charge: Keyword = .{ .word = "charge", .list = true, .parts = &.{ .{ .number = "amount" }, word(&.{ "onstart", "onend", "perhour", "perday", "perweek" }) } };
pub const chargeset: Keyword = .{ .word = "chargeset", .list = true, .parts = &.{list(&.{ id("account"), optional(&.{ .{ .number = "share" }, .{ .literal = "%" } }) })} };
pub const complete: Keyword = .{ .word = "complete", .parts = &.{.{ .number = "percent" }} };
pub const depends: Keyword = .{ .word = "depends", .list = true, .parts = &.{list(&.{ .{ .task_ref = "task" }, block(.dependency) })} };
pub const precedes: Keyword = .{ .word = "precedes", .list = true, .parts = &.{list(&.{ .{ .task_ref = "task" }, block(.dependency) })} };
pub const duration_task: Keyword = .{ .word = "duration", .parts = &.{duration} };
pub const effort: Keyword = .{ .word = "effort", .parts = &.{duration} };
pub const effortdone: Keyword = .{ .word = "effortdone", .parts = &.{duration} };
pub const effortleft: Keyword = .{ .word = "effortleft", .parts = &.{duration} };
pub const length: Keyword = .{ .word = "length", .parts = &.{duration} };
pub const end: Keyword = .{ .word = "end", .parts = &.{date} };
pub const start: Keyword = .{ .word = "start", .parts = &.{date} };
pub const maxend: Keyword = .{ .word = "maxend", .parts = &.{date} };
pub const maxstart: Keyword = .{ .word = "maxstart", .parts = &.{date} };
pub const minend: Keyword = .{ .word = "minend", .parts = &.{date} };
pub const minstart: Keyword = .{ .word = "minstart", .parts = &.{date} };
pub const startcredit: Keyword = .{ .word = "startcredit", .support = .deprecated, .parts = &.{number} };
pub const endcredit: Keyword = .{ .word = "endcredit", .support = .deprecated, .parts = &.{number} };
pub const account_task: Keyword = .{ .word = "account", .id = "account.task", .support = .removed, .parts = &.{id("account")} };
pub const fail: Keyword = .{ .word = "fail", .list = true, .parts = &.{.expression} };
pub const warn: Keyword = .{ .word = "warn", .list = true, .parts = &.{.expression} };
pub const flags_task: Keyword = .{ .word = "flags", .id = "flags.task", .list = true, .parts = &.{P.set(&.{id("ID")})} };
pub const limits_task: Keyword = .{ .word = "limits", .id = "limits.task", .parts = &.{block(.limits)} };
pub const milestone: Keyword = .{ .word = "milestone" };
pub const scheduled: Keyword = .{ .word = "scheduled" };
pub const note_task: Keyword = .{ .word = "note", .id = "note.task", .parts = &.{string("STRING")} };
pub const period_task: Keyword = .{ .word = "period", .id = "period.task", .parts = &.{interval1} };
pub const priority: Keyword = .{ .word = "priority", .parts = &.{.{ .integer = "value" }} };
pub const projectid_task: Keyword = .{ .word = "projectid", .id = "projectid.task", .parts = &.{id("ID")} };
/// a scenario given stays in effect after it (Parser.zig)
pub const purge: Keyword = .{ .word = "purge", .list = true, .parts = &.{ optional(&.{.scenario}), id("attribute") } };
pub const responsible: Keyword = .{ .word = "responsible", .list = true, .parts = &.{P.set(&.{id("resource")})} };
pub const scheduling: Keyword = .{ .word = "scheduling", .parts = &.{word(&.{ "alap", "asap" })} };
pub const schedulingmode: Keyword = .{ .word = "schedulingmode", .parts = &.{word(&.{ "planning", "projection" })} };
pub const shift_task: Keyword = .{ .word = "shift", .id = "shift.task", .support = .deprecated, .parts = &.{shift_list} };
pub const shifts_task: Keyword = .{ .word = "shifts", .id = "shifts.task", .parts = &.{shift_list} };
pub const supplement_task: Keyword = .{ .word = "supplement", .id = "supplement.task", .parts = &.{ word(&.{"task"}), id("task ID"), block(.task) } };

// in an allocation
pub const alternative: Keyword = .{ .word = "alternative", .parts = &.{list(&.{id("resource")})} };
pub const mandatory: Keyword = .{ .word = "mandatory" };
pub const persistent: Keyword = .{ .word = "persistent" };
pub const select: Keyword = .{ .word = "select", .parts = &.{word(&.{ "maxloaded", "minloaded", "minallocated", "order", "random" })} };
pub const shift_allocate: Keyword = .{ .word = "shift", .id = "shift.allocate", .support = .deprecated, .parts = &.{ id("shift"), optional(&.{interval1}) } };
pub const limits_allocate: Keyword = .{ .word = "limits", .id = "limits.allocate", .support = .removed, .parts = &.{block(.limits)} };
pub const shifts_allocate: Keyword = .{ .word = "shifts", .id = "shifts.allocate", .parts = &.{shift_list} };

// in a dependency
pub const gapduration: Keyword = .{ .word = "gapduration", .parts = &.{P.gap} };
pub const gaplength: Keyword = .{ .word = "gaplength", .parts = &.{P.gap} };
pub const onend: Keyword = .{ .word = "onend" };
pub const onstart: Keyword = .{ .word = "onstart" };

// in a booking
pub const overtime: Keyword = .{ .word = "overtime", .id = "overtime.booking", .parts = &.{.{ .integer = "value" }} };
pub const sloppy: Keyword = .{ .word = "sloppy", .id = "sloppy.booking", .parts = &.{.{ .integer = "sloppyness" }} };

// limits, and what each may say of itself
fn limit(comptime w: []const u8) Keyword {
    // zwanzig-disable-next-line stack-escape-engine -- called only at compile time: the list is static
    return .{ .word = w, .parts = &.{ duration, block(.limit) } };
}
pub const dailymax = limit("dailymax");
pub const dailymin = limit("dailymin");
pub const weeklymax = limit("weeklymax");
pub const weeklymin = limit("weeklymin");
pub const monthlymax = limit("monthlymax");
pub const monthlymin = limit("monthlymin");
pub const maximum = limit("maximum");
pub const minimum = limit("minimum");
pub const end_limit: Keyword = .{ .word = "end", .id = "end.limit", .parts = &.{date} };
pub const start_limit: Keyword = .{ .word = "start", .id = "start.limit", .parts = &.{date} };
pub const period_limit: Keyword = .{ .word = "period", .id = "period.limit", .parts = &.{interval1} };
pub const resources_limit: Keyword = .{ .word = "resources", .id = "resources.limit", .parts = &.{P.set(&.{id("resource")})} };

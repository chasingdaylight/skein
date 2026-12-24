//! The keywords of resources, shifts and accounts, from the syntax
//! TaskJuggler's manual gives each (#471)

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

const interval3: P.Part = .{ .interval = .end_optional };
const shift_list: P.Part = list(&.{ id("shift"), optional(&.{.{ .interval = .end_required }}) });

pub const resource: Keyword = .{ .word = "resource", .parts = project.header ++ &[_]P.Part{block(.resource)} };

pub const booking_resource: Keyword = .{ .word = "booking", .id = "booking.resource", .list = true, .parts = &.{ .{ .absolute_id = "task" }, P.set(&.{interval3}), block(.booking) } };
pub const efficiency: Keyword = .{ .word = "efficiency", .parts = &.{.{ .number = "efficiency" }} };
pub const email: Keyword = .{ .word = "email", .parts = &.{string("STRING")} };
pub const flags_resource: Keyword = .{ .word = "flags", .id = "flags.resource", .list = true, .parts = &.{P.set(&.{id("ID")})} };
pub const leaveallowance: Keyword = .{ .word = "leaveallowances", .id = "leaveallowance", .parts = &.{list(&.{ word(&.{"annual"}), date, optional(&.{.{ .literal = "-" }}), duration })} };
pub const limits_resource: Keyword = .{ .word = "limits", .id = "limits.resource", .parts = &.{block(.limits)} };
pub const managers: Keyword = .{ .word = "managers", .list = true, .parts = &.{P.set(&.{id("resource")})} };
pub const rate_resource: Keyword = .{ .word = "rate", .id = "rate.resource", .parts = &.{.{ .number = "rate" }} };
pub const shift_resource: Keyword = .{ .word = "shift", .id = "shift.resource", .support = .deprecated, .parts = &.{shift_list} };
pub const shifts_resource: Keyword = .{ .word = "shifts", .id = "shifts.resource", .parts = &.{shift_list} };
pub const supplement_resource: Keyword = .{ .word = "supplement", .id = "supplement.resource", .parts = &.{ id("resource"), block(.resource) } };
pub const vacation_resource: Keyword = .{ .word = "vacation", .id = "vacation.resource", .parts = &.{ optional(&.{string("name")}), P.set(&.{interval3}) } };
pub const workinghours_resource: Keyword = .{ .word = "workinghours", .id = "workinghours.resource", .list = true, .parts = project.workinghours.parts };

pub const shift: Keyword = .{ .word = "shift", .parts = project.header ++ &[_]P.Part{block(.shift)} };
pub const replace: Keyword = .{ .word = "replace" };
pub const timezone_shift: Keyword = .{ .word = "timezone", .id = "timezone.shift", .parts = &.{string("zone")} };
pub const vacation_shift: Keyword = .{ .word = "vacation", .id = "vacation.shift", .parts = &.{ optional(&.{string("name")}), optional(&.{P.set(&.{interval3})}) } };
pub const workinghours_shift: Keyword = .{ .word = "workinghours", .id = "workinghours.shift", .list = true, .parts = project.workinghours.parts };

pub const account: Keyword = .{ .word = "account", .parts = project.header ++ &[_]P.Part{block(.account)} };
pub const aggregate: Keyword = .{ .word = "aggregate", .parts = &.{word(&.{ "resources", "tasks" })} };
pub const credits: Keyword = .{ .word = "credits", .list = true, .parts = &.{P.set(&.{ date, string("description"), .{ .number = "amount" } })} };
pub const flags_account: Keyword = .{ .word = "flags", .id = "flags.account", .list = true, .parts = &.{P.set(&.{id("ID")})} };

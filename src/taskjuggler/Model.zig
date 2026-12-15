//! What Skein takes of a TaskJuggler project (read.zig), in Skein's terms:
//! days are whole and inclusive, amounts are written as Skein writes them
//! (`2.5d`), rates are a day's, as TaskJuggler gives them.

// implements: DES-013
// cspell:ignore alap onend
const std = @import("std");

const Message = @import("Message.zig");
const day = @import("../planning/day.zig");
const planning_accounts = @import("../planning/accounts.zig");
const report_model = @import("report_model.zig");
const values = @import("values.zig");
const Tree = @import("grammar/Tree.zig");

const Model = @This();

id: []const u8 = "",
name: []const u8 = "",
/// the project's first and last day
start: ?day.Day = null,
last: ?day.Day = null,
/// the ID of the scenario read: the one Skein schedules (#481)
scenario: []const u8 = "plan",
/// `now`: the day the plan is as of
now: ?day.Day = null,
/// the minute of the day of `now`
now_minute: u16 = 0,
/// whether `trackingscenario` names the scenario Skein schedules, or one
/// it is under: it is projected from `now`, nothing booked before it
projection: bool = false,
currency: []const u8 = "",
/// a day's, for resources that give none
rate: ?f64 = null,
/// of a working day
hours_a_day: f64 = 8,
/// the minutes of a slot: `timingresolution`, else the largest the zone allows
slot: u16 = 60,
/// `timezone`, when the project sets one
timezone: ?[]const u8 = null,
/// the working hours of each day of the week, Monday first
week: values.Week = values.default_week,
holidays: []const values.Range = &.{},
resources: []const Resource = &.{},
accounts: []const Account = &.{},
tasks: []const Task = &.{},
/// what Skein has no place for, by keyword, in the order first met
skipped: []const Skip = &.{},
/// the warnings of what is read, besides the plan's (read_sheets.zig)
messages: []const Message = &.{},
/// the journal: its entries and the statuses of sheets, by date (read_journal.zig)
journal: []const Entry = &.{},
/// the reports Skein renders (read_reports.zig)
reports: []const report_model.Report = &.{},
/// `balance`: the accounts of a profit and loss
balance: ?report_model.Balance = null,
/// `timeformat`: how the reports write dates
timeformat: ?[]const u8 = null,
/// the alert levels, the least first (`alertlevels`)
alert_levels: []const []const u8 = &default_alerts,

pub const default_alerts = [_][]const u8{ "green", "yellow", "red" };

/// An entry of the journal (#482): a `journalentry`, or the `status` of
/// a time sheet or a status sheet
pub const Entry = struct {
    day: day.Day,
    /// the minute of its day
    minute: u16 = 0,
    headline: []const u8,
    /// the alert level, as written; the least where none is
    alert: []const u8 = "green",
    author: ?[]const u8 = null,
    summary: []const u8 = "",
    details: []const u8 = "",
    flags: []const []const u8 = &.{},
    /// what it is of, by full ID: a task or a resource; neither, the project
    task: ?[]const u8 = null,
    resource: ?[]const u8 = null,
    source: Source = .journal,
    file: []const u8,
    line: u32,

    pub const Source = enum { journal, timesheet, statussheet };
};

pub const Resource = struct {
    id: []const u8,
    name: []const u8,
    /// the group it is in
    parent: ?[]const u8 = null,
    /// a day's
    rate: ?f64 = null,
    efficiency: ?f64 = null,
    /// hours booked at most: a day, a week, a month
    limits: [3]?f64 = @splat(null),
    absent: []const values.Range = &.{},
    /// its own week, when it has one: the project's as it was where the
    /// resource is declared, with its own `workinghours` over it
    week: ?values.Week = null,
    /// its shifts, whose hours replace its own in their intervals
    shifts: []const values.Shift = &.{},
    /// its login on the forge (`Login`, declared with `extend resource`)
    login: ?[]const u8 = null,
    flags: []const []const u8 = &.{},
    checks: []const Check = &.{},
    line: u32 = 0,
};

/// Work done: a resource booked to a task for a span of time (`booking`)
pub const Booking = struct {
    resource: []const u8,
    /// minutes from the epoch's midnight: the first, and the one after the last
    from: i64,
    to: i64,
    /// `overtime`: 1 books off-duty hours too, 2 leave too
    overtime: u8 = 0,
    /// `sloppy`: 1 lets off-duty hours go unbooked, 2 leave too
    sloppy: u8 = 0,
    file: []const u8,
    line: u32,
};

/// A `fail` or `warn` of a task or a resource: a logical expression tj3
/// evaluates after scheduling, reported when it is true
pub const Check = struct {
    fail: bool,
    expr: *const Tree.Expr,
    file: []const u8,
    line: u32,
};

pub const Account = struct {
    id: []const u8,
    name: []const u8,
    parent: ?[]const u8 = null,
    revenue: bool = false,
    /// `credits`: amounts booked to it on their days
    credits: []const Credit = &.{},
};

/// An amount booked to an account on a day
pub const Credit = planning_accounts.Credit;

pub const Dependency = struct {
    /// the task depended on, by its full ID
    target: []const u8,
    /// on the target's start, not its end
    on_start: bool = false,
    /// days to wait after it, up, negative for a lead: of `gaplength` or `gapduration`
    gap: i32 = 0,
    /// `gaplength`: working time to wait, as Skein writes an amount
    gap_length: ?[]const u8 = null,
    /// `gapduration`: calendar time to wait, in minutes, negative for a lead
    gap_duration: ?i64 = null,
};

pub const Task = struct {
    /// its full ID: its parents' and its own, with dots (`release.design`)
    id: []const u8,
    name: []const u8,
    parent: ?[]const u8 = null,
    /// what an `extend`ed text attribute `Skein` gives: the ID it had in Skein
    skein_id: ?[]const u8 = null,
    /// the line `Skein` is written on
    skein_line: u32 = 0,
    effort: ?[]const u8 = null,
    /// `effortdone` and `effortleft`, as written
    effort_done: ?[]const u8 = null,
    effort_left: ?[]const u8 = null,
    length: ?[]const u8 = null,
    /// `duration`: calendar time, in minutes
    duration: ?u64 = null,
    milestone: bool = false,
    /// no tasks under it, no size and no allocation, its own or inherited:
    /// tj3 makes it a milestone when one end alone places it
    unsized: bool = false,
    start: ?day.Day = null,
    last: ?day.Day = null,
    /// the times of day of `start` and `end`, in minutes, where written later than midnight
    start_minute: ?u16 = null,
    end_minute: ?u16 = null,
    /// `scheduling alap`
    late: bool = false,
    /// `minstart`, `maxstart`: the first and last day it may start; `minend`,
    /// `maxend`: the first and last day it may end on; checked after scheduling
    min_start: ?day.Day = null,
    max_start: ?day.Day = null,
    min_end: ?day.Day = null,
    max_end: ?day.Day = null,
    priority: ?u32 = null,
    depends: []const Dependency = &.{},
    /// each allocation: a resource, or alternatives `ann|ben`
    allocate: []const []const u8 = &.{},
    /// what each allocation says besides who
    allocate_options: []const AllocateOptions = &.{},
    account: ?[]const u8 = null,
    start_charge: ?f64 = null,
    end_charge: ?f64 = null,
    /// `limits` of the task: the most it takes of each of its people
    daily: ?[]const u8 = null,
    weekly: ?[]const u8 = null,
    note: []const u8 = "",
    flags: []const []const u8 = &.{},
    checks: []const Check = &.{},
    /// its own and those its resources' `booking`s give it
    bookings: []const Booking = &.{},
    /// its shifts, out of whose hours it is not worked in their intervals
    shifts: []const values.Shift = &.{},
    /// the values of the attributes `extend` declares for tasks, but `Skein`
    attributes: []const Attribute = &.{},
    file: []const u8 = "",
    line: u32 = 0,

    pub fn attribute(self: *const Task, name: []const u8) ?*const Attribute {
        for (self.attributes) |*a| if (std.mem.eql(u8, a.name, name)) return a;
        return null;
    }
};

/// What an allocation says besides who: `persistent`, `mandatory`, `select`
pub const AllocateOptions = struct {
    persistent: bool = false,
    mandatory: bool = false,
    /// the mode of `select`, as written
    select: ?[]const u8 = null,
    /// the shifts it books in (`shifts`)
    shifts: []const values.Shift = &.{},
};

/// An attribute of the user's own (`extend`), its value as written
pub const Attribute = struct {
    name: []const u8,
    value: []const u8,
    line: u32,
};

/// A keyword Skein has no place for, how often it came, and where first
pub const Skip = struct {
    what: []const u8,
    count: u32,
    file: []const u8,
    line: u32,
};

pub fn resource(self: *const Model, id: []const u8) ?*const Resource {
    for (self.resources) |*r| if (std.mem.eql(u8, r.id, id)) return r;
    return null;
}

/// Whether `id` is a group: a resource others are in
pub fn isGroup(self: *const Model, id: []const u8) bool {
    for (self.resources) |r| if (r.parent) |p| if (std.mem.eql(u8, p, id)) return true;
    return false;
}

/// The handles of the resources of the group `id`, its groups' too, that are no group
pub fn members(self: *const Model, arena: std.mem.Allocator, id: []const u8) std.mem.Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (self.resources) |r| {
        const p = r.parent orelse continue;
        if (!std.mem.eql(u8, p, id)) continue;
        if (self.isGroup(r.id)) try out.appendSlice(arena, try self.members(arena, r.id)) else try out.append(arena, self.handle(r.id));
    }
    return out.items;
}

/// What names the resource `id` in Skein: its login, else its ID
pub fn handle(self: *const Model, id: []const u8) []const u8 {
    const r = self.resource(id) orelse return id;
    return r.login orelse id;
}

/// An allocation (`ann|ben`, alternatives) with the handles of its resources
pub fn handles(self: *const Model, arena: std.mem.Allocator, allocation: []const u8) std.mem.Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var it = std.mem.splitScalar(u8, allocation, '|');
    while (it.next()) |id| try out.print(arena, "{s}{s}", .{ if (out.items.len > 0) "|" else "", self.handle(id) });
    return out.items;
}

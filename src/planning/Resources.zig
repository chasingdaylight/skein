//! The people who do the work, as `.skein/resources.toml` lists them, and
//! the project's calendar:
//!
//!     [calendar]
//!     workdays = ["mon", "tue", "wed", "thu", "fri"]
//!     hours = 8
//!     holidays = [2027-12-24, 2027-12-31]
//!
//!     [people.ann]
//!     name = "Ann Example"
//!     share = 0.8                  # of full time; or `hours = 32` a week
//!     absent = [2027-04-02, [2027-03-08, 2027-03-12]]
//!     workdays = ["mon", "tue", "wed", "thu"]
//!     limits = { day = 6, week = 24, month = 90 }   # hours booked, at most
//!     efficiency = 1.2             # work done per hour booked; 0 for a room
//!
//!     [[people.ann.periods]]       # another week, from a day to a day
//!     from = 2027-04-01
//!     to = 2027-06-30
//!     share = 0.5
//!
//!     [teams.web]
//!     members = ["ann", "ben"]
//!
//! People are named by a handle the project chooses, which work items
//! give as their assignees; a team stands for its members. Rates, the
//! currency and accounts are in accounts.zig.
//!
//! A project whose plan is a TaskJuggler file (`[schedule] file`, #473)
//! takes them from it, as `skein import taskjuggler` would write them: a
//! resource's handle is its `Login`, else its ID.

const std = @import("std");
const Io = std.Io;

const Calendar = @import("Calendar.zig");
const Graph = @import("../graph/Graph.zig");
const Project = @import("../Project.zig");
const Reader = @import("../schema/Reader.zig");
const Workspace = @import("../commands/Workspace.zig");
const Report = @import("../Report.zig");
const toml = @import("../toml.zig");
const account = @import("accounts.zig");
const resources_file = @import("../taskjuggler/resources_file.zig");
const day = @import("day.zig");

const Resources = @This();

pub const file = Project.dir_name ++ "/resources.toml";

/// the project's calendar: every day, without a `[calendar]`
calendar: Calendar = .every_day,
people: []const Person = &.{},
/// `[teams.NAME] members = [...]`: a team as an assignee stands for its members
teams: []const Team = &.{},
/// `[cost] currency`, written after amounts of money; empty for none
currency: []const u8 = "",
/// `[accounts]`, in the order written
accounts: []const account.Account = &.{},

/// No people, and every day a working day: a project without the file
pub const none: Resources = .{};

pub const Person = struct {
    handle: []const u8,
    name: []const u8 = "",
    /// of full time: the hours of the calendar's working days
    share: f64 = 1,
    /// hours a week, in place of a share
    weekly_hours: ?f64 = null,
    /// the project's, with the person's own week and absences
    calendar: Calendar,
    /// the most hours booked a day, a week and a month, beside their capacity
    day_limit: ?f64 = null,
    week_limit: ?f64 = null,
    month_limit: ?f64 = null,
    /// the work done per hour booked; 0 for what must be free and does none
    efficiency: f64 = 1,
    /// when their week is another one, in the order written: the first that has the day
    periods: []const Period = &.{},
    /// what an hour booked costs: their own rate, else `[cost] rate`
    rate: ?f64 = null,
    /// where the person is declared
    line: u32 = 0,

    /// The hours the person can work on `d`
    pub fn capacity(self: *const Person, d: day.Day) f64 {
        for (self.periods) |*p| if (d >= p.first and d <= p.last) {
            var cal = self.calendar;
            if (p.workdays) |w| cal.workdays = w;
            return hoursOn(&cal, d, if (p.weekly_hours == null) p.share orelse self.share else 1, p.weekly_hours orelse if (p.share == null) self.weekly_hours else null);
        };
        return hoursOn(&self.calendar, d, self.share, self.weekly_hours);
    }

    fn hoursOn(calendar: *const Calendar, d: day.Day, share: f64, weekly_hours: ?f64) f64 {
        if (!calendar.isWorking(d)) return 0;
        // a plan's spans of the day are the person's hours (#554)
        if (calendar.spans != null) return calendar.hoursOn(d);
        if (weekly_hours) |h| {
            var week: f64 = 0;
            for (calendar.workdays) |w| if (w) {
                week += 1;
            };
            return if (week == 0) 0 else h / week;
        }
        return share * calendar.hours;
    }
};

pub const Team = struct {
    name: []const u8,
    members: []const []const u8,
};

pub fn team(self: *const Resources, name: []const u8) ?*const Team {
    for (self.teams) |*t| if (std.mem.eql(u8, t.name, name)) return t;
    return null;
}

/// A time in which a person's week is another one
pub const Period = struct {
    first: day.Day,
    last: day.Day,
    share: ?f64 = null,
    weekly_hours: ?f64 = null,
    workdays: ?[7]bool = null,
};

pub fn person(self: *const Resources, handle: []const u8) ?*const Person {
    for (self.people) |*p| if (std.mem.eql(u8, p.handle, handle)) return p;
    return null;
}

/// The resources of the project; null when it has no resources file
pub fn load(arena: std.mem.Allocator, io: Io, root: Io.Dir, report: *Report) std.mem.Allocator.Error!?Resources {
    root.access(io, file, .{}) catch return null;
    const table = try Project.readToml(arena, io, root, file, report) orelse return .{};
    return try fromTable(arena, table, file, report);
}

/// The resources of the project `ws`: its own file, else those of its
/// planning repository (`[planning] repository`), which shares its people
/// and calendar; null when neither has any
pub fn of(arena: std.mem.Allocator, io: Io, ws: *const Workspace, report: *Report) std.mem.Allocator.Error!?Resources {
    if (ws.graph.plan) |*plan| return try fromPlan(arena, plan);
    if (try load(arena, io, ws.root, report)) |own| return own;
    const name = ws.project.planning_repository orelse return null;
    const member = ws.network.member(name) orelse return null;
    const text = member.resources orelse return null;
    // what is wrong with the planning repository's file is for its own `check`
    var diag: toml.Diagnostic = .{};
    const table = toml.parse(arena, text, &diag) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidToml => return null,
    };
    var ignored: Report = .{ .arena = arena };
    return try fromTable(arena, table, try arena.print("{s}:{s}", .{ name, file }), &ignored);
}

/// The resources of a TaskJuggler plan, each person at the line of its resource.
/// Panics if what is written of the plan is not TOML: a broken invariant.
pub fn fromPlan(arena: std.mem.Allocator, plan: *const Graph.Plan) std.mem.Allocator.Error!Resources {
    var diag: toml.Diagnostic = .{};
    const table = toml.parse(arena, try resources_file.text(arena, &plan.model), &diag) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidToml => std.debug.panic("the resources written of {s} are not TOML", .{plan.file}),
    };
    // what is wrong with the plan is reported as it is read
    var ignored: Report = .{ .arena = arena };
    var out = try fromTable(arena, table, plan.file, &ignored);
    out.calendar.spans = plan.model.week.days;
    const people = try arena.dupe(Person, out.people);
    for (people) |*p| {
        p.calendar.spans = plan.model.week.days;
        for (plan.model.resources) |r| if (std.mem.eql(u8, plan.model.handle(r.id), p.handle)) {
            p.line = r.line;
            if (r.week) |w| p.calendar.spans = w.days;
            p.calendar.shifts = r.shifts;
        };
    }
    out.people = people;
    return out;
}

/// The resources a table of `path` says
fn fromTable(arena: std.mem.Allocator, table: *const toml.Table, path: []const u8, report: *Report) std.mem.Allocator.Error!Resources {
    const r: Reader = .{ .report = report, .arena = arena, .file = path, .table = table };
    try r.known(&.{ "calendar", "people", "teams", "cost", "accounts" });
    var out: Resources = .{};
    if (try r.child("calendar")) |c| {
        try c.known(&.{ "workdays", "hours", "holidays" });
        out.calendar = .{ .workdays = try workdays(c) orelse weekdays, .hours = try number(c, "hours") orelse 8 };
        out.calendar.holidays = try days(c, "holidays");
    }
    var default_rate: ?f64 = null;
    if (try r.child("cost")) |c| {
        try c.known(&.{ "currency", "rate" });
        out.currency = try c.string("currency") orelse "";
        default_rate = try atLeastZero(c, "rate");
    }
    out.accounts = try account.read(r);
    var people: std.ArrayList(Person) = .empty;
    if (try r.child("people")) |list| {
        for (list.table.keys()) |handle| {
            const p = try list.child(handle) orelse continue;
            try p.known(&.{ "name", "share", "hours", "absent", "workdays", "limits", "efficiency", "periods", "rate", "day_rate" });
            const rate = try atLeastZero(p, "rate");
            const day_rate = try atLeastZero(p, "day_rate");
            if (rate != null and day_rate != null) try p.complain("day_rate", "give a rate an hour or a day, not both", .{});
            var cal = out.calendar;
            if (try workdays(p)) |w| cal.workdays = w;
            cal.absences = try ranges(p, "absent");
            const share = try number(p, "share");
            const hours = try number(p, "hours");
            if (share != null and hours != null) try p.complain("hours", "give a share or hours a week, not both", .{});
            var limit: [3]?f64 = @splat(null);
            if (try p.child("limits")) |limits| {
                try limits.known(&.{ "day", "week", "month" });
                for ([_][]const u8{ "day", "week", "month" }, &limit) |key, *l| l.* = try atLeastZero(limits, key);
            }
            try people.append(arena, .{
                .handle = handle,
                .name = try p.string("name") orelse "",
                .share = share orelse 1,
                .weekly_hours = if (share == null) hours else null,
                .calendar = cal,
                .line = list.table.placeOf(handle).line,
                .efficiency = try atLeastZero(p, "efficiency") orelse 1,
                .periods = try periods(p),
                .day_limit = limit[0],
                .week_limit = limit[1],
                .month_limit = limit[2],
                // a day is the calendar's working hours
                .rate = rate orelse if (day_rate) |d| (if (cal.hours > 0) d / cal.hours else 0) else default_rate,
            });
        }
    }
    out.people = people.items;
    var teams: std.ArrayList(Team) = .empty;
    if (try r.child("teams")) |list| for (list.table.keys()) |name| {
        const t = try list.child(name) orelse continue;
        try t.known(&.{"members"});
        if (out.person(name) != null) try t.complain("members", "'{s}' is both a person and a team", .{name});
        const members = try t.strings("members");
        for (members) |m| if (out.person(m) == null) try t.complain("members", "'{s}' is not among the people", .{m});
        try teams.append(arena, .{ .name = name, .members = members });
    };
    out.teams = teams.items;
    return out;
}

const weekdays: [7]bool = .{ true, true, true, true, true, false, false };
const day_names = [_][]const u8{ "mon", "tue", "wed", "thu", "fri", "sat", "sun" };

fn workdays(r: Reader) Reader.Error!?[7]bool {
    if (r.table.get("workdays") == null) return null;
    var out: [7]bool = @splat(false);
    for (try r.strings("workdays")) |name| {
        const i = for (day_names, 0..) |d, i| {
            if (std.mem.eql(u8, d, name)) break i;
        } else {
            try r.complain("workdays", "'{s}' is no day: mon, tue, wed, thu, fri, sat or sun", .{name});
            continue;
        };
        out[i] = true;
    }
    return out;
}

/// The periods of a person: `[[people.HANDLE.periods]]`
fn periods(p: Reader) Reader.Error![]const Period {
    var out: std.ArrayList(Period) = .empty;
    for (try p.children("periods")) |one| {
        try one.known(&.{ "from", "to", "share", "hours", "workdays" });
        const first = if (one.table.get("from")) |v| dateOf(v) else null;
        const last = if (one.table.get("to")) |v| dateOf(v) else null;
        const span = ordered(first, last) orelse {
            try one.complain("from", "a period needs its first and last day: from = 2027-04-01, to = 2027-06-30", .{});
            continue;
        };
        const share = try atLeastZero(one, "share");
        const hours = try atLeastZero(one, "hours");
        if (share != null and hours != null) try one.complain("hours", "give a share or hours a week, not both", .{});
        if (share == null and hours == null and one.table.get("workdays") == null) try one.complain("from", "a period needs what is other in it: share, hours or workdays", .{});
        try out.append(p.arena, .{ .first = span[0], .last = span[1], .share = share, .weekly_hours = if (share == null) hours else null, .workdays = try workdays(one) });
    }
    return out.items;
}

/// A number that is not negative; null when absent
fn atLeastZero(r: Reader, key: []const u8) Reader.Error!?f64 {
    const n = try number(r, key) orelse return null;
    if (n >= 0 and std.math.isFinite(n)) return n;
    try r.complain(key, "expected a number that is not negative", .{});
    return null;
}

/// A number, integer or not; null when absent
pub fn number(r: Reader, key: []const u8) Reader.Error!?f64 {
    const v = r.table.get(key) orelse return null;
    return switch (v) {
        .integer => |i| @floatFromInt(i),
        .float => |f| f,
        else => {
            try r.complain(key, "expected a number", .{});
            return null;
        },
    };
}

/// The days from first to last, when both are given and in order
fn ordered(first: ?day.Day, last: ?day.Day) ?[2]day.Day {
    const f = first orelse return null;
    const l = last orelse return null;
    return if (l < f) null else .{ f, l };
}

/// The day of a TOML date without a time
pub fn dateOf(v: toml.Value) ?day.Day {
    if (v != .datetime or v.datetime.time != null) return null;
    const d = v.datetime.date orelse return null;
    return day.fromCivil(d.year, d.month, d.day);
}

/// An array of dates
fn days(r: Reader, key: []const u8) Reader.Error![]const day.Day {
    const v = r.table.get(key) orelse return &.{};
    var out: std.ArrayList(day.Day) = .empty;
    if (v != .array) {
        try r.complain(key, "expected an array of dates, like 2027-12-24", .{});
        return &.{};
    }
    for (v.array.values()) |item| {
        try out.append(r.arena, dateOf(item) orelse {
            try r.complain(key, "expected an array of dates, like 2027-12-24", .{});
            return &.{};
        });
    }
    return out.items;
}

/// An array of dates and of `[first, last]` pairs of dates
fn ranges(r: Reader, key: []const u8) Reader.Error![]const Calendar.Range {
    const v = r.table.get(key) orelse return &.{};
    const message = "expected an array of dates and of [first, last] pairs of dates";
    var out: std.ArrayList(Calendar.Range) = .empty;
    if (v != .array) {
        try r.complain(key, message, .{});
        return &.{};
    }
    for (v.array.values()) |item| {
        if (dateOf(item)) |d| {
            try out.append(r.arena, .{ .first = d, .last = d });
            continue;
        }
        const pair = if (item == .array and item.array.values().len == 2) item.array.values() else {
            try r.complain(key, message, .{});
            return &.{};
        };
        const first = dateOf(pair[0]);
        const last = dateOf(pair[1]);
        const span = ordered(first, last) orelse {
            try r.complain(key, message, .{});
            return &.{};
        };
        try out.append(r.arena, .{ .first = span[0], .last = span[1] });
    }
    return out.items;
}

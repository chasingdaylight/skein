//! A report's calendar columns and chart (#482, #607): `hourly`, `daily`, `weekly`,
//! `monthly`, `quarterly` and `yearly` each become a column for each such
//! span of the column's period (else the report's, else the project's),
//! its cells the load of the row in that span; `chart` a Mermaid Gantt
//! chart of the report's tasks under its table. Skein's own rules until
//! #457 says what tj3 does: every hour of the day, titled `2027-03-01
//! 09:00`, at most a month of them; weeks from Monday, titled by their ISO week
//! (`2027-W09`), months `2027-03`, quarters `2027-Q1`, years `2027`, or by
//! `timeformat1` and `timeformat2` of the span's first day; a load of
//! nothing is an empty cell; Mermaid places the chart's scale.

// cspell:ignore timeformat
const std = @import("std");

const Data = @import("Data.zig");
const day = @import("../../planning/day.zig");
const report_model = @import("../../taskjuggler/report_model.zig");
const timeformat = @import("../../taskjuggler/timeformat.zig");

const Error = Data.Error;
const Report = report_model.Report;
const eql = std.mem.eql;

/// A column of the table as shown: one written, or a span of a calendar column
pub const Shown = struct {
    column: *const report_model.Column,
    title: ?[]const u8 = null,
    /// the days its cells count: of a calendar span, of the column, else the report's
    days: ?Data.Days = null,
    /// a span of a calendar column: the row's load in it
    span: bool = false,
    /// an hour's span: its minutes, the first and the one after the last
    minutes: ?struct { from: i64, to: i64 } = null,
};

pub fn isCalendar(id: []const u8) bool {
    for ([_][]const u8{ "hourly", "daily", "weekly", "monthly", "quarterly", "yearly" }) |c| if (eql(u8, c, id)) return true;
    return false;
}

/// The days of `start` to `end`, minutes from the epoch, the one after the last
pub fn daysOf(from: ?i64, to: ?i64) ?Data.Days {
    if (from == null and to == null) return null;
    return .{
        .first = if (from) |s| @intCast(@divFloor(s, 24 * 60)) else std.math.minInt(day.Day),
        .last = if (to) |e| @intCast(@divFloor(e - 1, 24 * 60)) else std.math.maxInt(day.Day),
    };
}

/// The columns of `cols` as the table shows them; `chart` left out
pub fn expand(d: *const Data, rep: *const Report, cols: []const report_model.Column) Error![]const Shown {
    const a = d.arena;
    var out: std.ArrayList(Shown) = .empty;
    const report_days = daysOf(rep.start, rep.end);
    for (cols) |*c| {
        if (eql(u8, c.id, "chart")) continue;
        const own = daysOf(c.start, c.end) orelse report_days;
        if (!isCalendar(c.id)) {
            try out.append(a, .{ .column = c, .days = own });
            continue;
        }
        const whole = own orelse Data.Days{ .first = d.model.start orelse continue, .last = d.model.last orelse continue };
        if (whole.last < whole.first or whole.last - whole.first > 3660) continue;
        if (eql(u8, c.id, "hourly")) {
            // a month of hours at most
            if (whole.last - whole.first > 31) continue;
            var h: i64 = @as(i64, whole.first) * 24 * 60;
            while (h < (@as(i64, whole.last) + 1) * 24 * 60) : (h += 60) {
                const on: day.Day = @intCast(@divFloor(h, 24 * 60));
                try out.append(a, .{ .column = c, .title = try hourTitle(a, c, h), .days = .{ .first = on, .last = on }, .span = true, .minutes = .{ .from = h, .to = h + 60 } });
            }
            continue;
        }
        var at = spanStart(c.id, whole.first);
        while (at <= whole.last) {
            const next = after(c.id, at);
            const span: Data.Days = .{ .first = @max(at, whole.first), .last = @min(next - 1, whole.last) };
            try out.append(a, .{ .column = c, .title = try title(a, c, at), .days = span, .span = true });
            at = next;
        }
    }
    return out.items;
}

/// The first day of the span of `id` that `d` is in
fn spanStart(id: []const u8, d: day.Day) day.Day {
    if (eql(u8, id, "weekly")) return day.monday(d);
    if (eql(u8, id, "daily")) return d;
    const c = day.civil(d);
    if (eql(u8, id, "monthly")) return day.fromCivil(c.year, c.month, 1);
    if (eql(u8, id, "quarterly")) return day.fromCivil(c.year, (c.month - 1) / 3 * 3 + 1, 1);
    return day.fromCivil(c.year, 1, 1);
}

/// The first day of the span of `id` after the one that starts on `d`
fn after(id: []const u8, d: day.Day) day.Day {
    if (eql(u8, id, "daily")) return d + 1;
    if (eql(u8, id, "weekly")) return d + 7;
    const c = day.civil(d);
    const months: u32 = if (eql(u8, id, "monthly")) 1 else if (eql(u8, id, "quarterly")) 3 else 12;
    const m = c.month - 1 + months;
    return day.fromCivil(c.year + @as(i32, @intCast(m / 12)), m % 12 + 1, 1);
}

/// `2027-03-01 09:00`, or by the column's formats
fn hourTitle(a: std.mem.Allocator, c: *const report_model.Column, minutes: i64) Error![]const u8 {
    if (try formatted(a, c, minutes * 60)) |t| return t;
    return timeformat.format(a, "%Y-%m-%d %H:%M", minutes * 60, 0);
}

fn title(a: std.mem.Allocator, c: *const report_model.Column, d: day.Day) Error![]const u8 {
    if (try formatted(a, c, @as(i64, d) * 86400)) |t| return t;
    const civil = day.civil(d);
    if (eql(u8, c.id, "daily")) return a.dupe(u8, &day.format(d));
    if (eql(u8, c.id, "weekly")) return a.dupe(u8, &day.isoWeek(d));
    if (eql(u8, c.id, "monthly")) return a.print("{d}-{d:0>2}", .{ civil.year, civil.month });
    if (eql(u8, c.id, "quarterly")) return a.print("{d}-Q{d}", .{ civil.year, (civil.month - 1) / 3 + 1 });
    return a.print("{d}", .{civil.year});
}

/// The title by the column's `timeformat1` and `timeformat2`, null without either
fn formatted(a: std.mem.Allocator, c: *const report_model.Column, at: i64) Error!?[]const u8 {
    if (c.timeformat1 == null and c.timeformat2 == null) return null;
    const one = if (c.timeformat1) |f| try timeformat.format(a, f, at, 0) else "";
    const two = if (c.timeformat2) |f| try timeformat.format(a, f, at, 0) else "";
    return std.mem.trim(u8, try a.print("{s} {s}", .{ one, two }), " ");
}

/// Whether the report has a `chart` column
pub fn hasChart(cols: []const report_model.Column) bool {
    for (cols) |c| if (eql(u8, c.id, "chart")) return true;
    return false;
}

/// A Mermaid Gantt chart of the tasks `tasks`, by their places in the model
pub fn chart(d: *const Data, tasks: []const usize) Error![]const u8 {
    const a = d.arena;
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "```mermaid\ngantt\n  dateFormat YYYY-MM-DD\n");
    var n: usize = 0;
    for (tasks) |i| {
        const s = d.span(i) orelse continue;
        const first: day.Day = @intCast(@divFloor(s.start, 24 * 60));
        // the day after its last: Mermaid's end is not in the bar
        const end: day.Day = @intCast(@divFloor(s.end + 24 * 60 - 1, 24 * 60));
        n += 1;
        const name = try label(a, d.model.tasks[i].name);
        if (end <= first) {
            try out.print(a, "  {s} :milestone, t{d}, {s}, 0d\n", .{ name, n, &day.format(first) });
        } else try out.print(a, "  {s} :t{d}, {s}, {s}\n", .{ name, n, &day.format(first), &day.format(end) });
    }
    try out.appendSlice(a, "```\n\n");
    return if (n == 0) "" else out.items;
}

/// A name Mermaid takes as a task's: no colon or hash, which it reads as syntax
fn label(a: std.mem.Allocator, name: []const u8) Error![]const u8 {
    const out = try a.dupe(u8, if (name.len > 0) name else "task");
    for (out) |*c| if (c.* == ':' or c.* == '#' or c.* == ';') {
        c.* = ' ';
    };
    return out;
}

//! The plan as a TaskJuggler project file (`skein export tjp`), for those
//! who use TaskJuggler itself beside Skein: the project's interval and
//! calendar, the people with their rates, working time, leaves and limits,
//! the teams' members where they are assigned, the accounts, the work as
//! tasks with their sizes, dependencies, allocations, priorities and
//! charges, and one task report. Each task keeps its Skein ID in a text
//! attribute `Skein`, which `skein import taskjuggler` reads back. What
//! TaskJuggler has no place for is said in comments at the top.

// cspell:ignore alap onend
const std = @import("std");

const Resources = @import("../planning/Resources.zig");
const Work = @import("../planning/Work.zig");
const accounts = @import("../planning/accounts.zig");
const day = @import("../planning/day.zig");
const schedule = @import("../planning/schedule.zig");
const values = @import("values.zig");

const Error = std.mem.Allocator.Error;

/// The project's start when nothing is scheduled
const default_start = day.parse("2027-01-01") orelse @compileError("not a date");

pub const Input = struct {
    name: []const u8,
    works: []const Work,
    resources: *const Resources,
    settings: schedule.Settings,
    /// the schedule Skein gives, for the project's interval
    entries: []const schedule.Entry,
};

/// The project file in its parts, for a plan written over several files
pub const Parts = struct {
    /// the project header, with the declarations of the attributes used
    header: []const u8,
    /// the holidays, the accounts and the people
    resources: []const u8,
    tasks: []const u8,
    /// one task report, for TaskJuggler itself
    report: []const u8,
    /// what TaskJuggler has no place for
    notes: []const []const u8,
    /// each work item's full ID in TaskJuggler, by its place in the works
    tj: []const []const u8,
};

pub fn parts(arena: std.mem.Allocator, in: Input) Error!Parts {
    var w: Writer = .{ .arena = arena, .in = in };
    try w.ids();
    try w.body();
    const o = w.out.items;
    return .{ .header = o[0..w.marks[0]], .resources = o[w.marks[0]..w.marks[1]], .tasks = o[w.marks[1]..w.marks[2]], .report = o[w.marks[2]..], .notes = w.notes.keys(), .tj = w.tj };
}

pub fn project(arena: std.mem.Allocator, in: Input) Error![]const u8 {
    const p = try parts(arena, in);
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "# The plan of a Skein project, written by 'skein export tjp'.\n");
    for (p.notes) |n| try out.print(arena, "# Not in TaskJuggler's terms: {s}\n", .{n});
    try out.append(arena, '\n');
    for ([_][]const u8{ p.header, p.resources, p.tasks, p.report }) |part| try out.appendSlice(arena, part);
    return out.items;
}

const Writer = struct {
    arena: std.mem.Allocator,
    in: Input,
    out: std.ArrayList(u8) = .empty,
    notes: std.array_hash_map.String(void) = .empty,
    /// each work item's full ID in TaskJuggler, by its place
    tj: []const []const u8 = &.{},
    /// where the header, the resources and the tasks end
    marks: [3]usize = .{ 0, 0, 0 },

    fn note(self: *Writer, comptime fmt: []const u8, args: anytype) Error!void {
        try self.notes.put(self.arena, try self.arena.print(fmt, args), {});
    }

    /// TaskJuggler's IDs: letters, digits and `_`, one level of the task tree each
    fn ids(self: *Writer) Error!void {
        const works = self.in.works;
        const local = try self.arena.alloc([]const u8, works.len);
        for (works, local) |w, *l| {
            // `release.build` under `release` is `build` there
            var own = w.id;
            if (parentOf(&w)) |p| if (Work.find(works, p) != null and std.mem.startsWith(u8, w.id, p) and w.id.len > p.len + 1 and w.id[p.len] == '.') {
                own = w.id[p.len + 1 ..];
            };
            var id = try self.arena.dupe(u8, own);
            for (id) |*c| if (!std.ascii.isAlphanumeric(c.*) and c.* != '_') {
                c.* = '_';
            };
            if (id.len == 0 or std.ascii.isDigit(id[0])) id = try self.arena.print("t_{s}", .{id});
            l.* = id;
        }
        // the same among siblings: a number after
        for (local, 0..) |*l, i| {
            const base = l.*;
            var n: u32 = 2;
            while (taken(works, local[0..i], works[i], l.*)) : (n += 1) l.* = try self.arena.print("{s}_{d}", .{ base, n });
        }
        const full = try self.arena.alloc([]const u8, works.len);
        for (works, 0..) |*w, i| full[i] = try self.fullId(works, local, w, 0);
        self.tj = full;
    }

    fn fullId(self: *Writer, works: []const Work, local: []const []const u8, w: *const Work, depth: usize) Error![]const u8 {
        const i = indexOf(works, w.id) orelse return w.id;
        const p = parentOf(w) orelse return local[i];
        const parent = Work.find(works, p) orelse return local[i];
        if (depth > works.len) return local[i];
        return self.arena.print("{s}.{s}", .{ try self.fullId(works, local, parent, depth + 1), local[i] });
    }

    fn body(self: *Writer) Error!void {
        const a = self.arena;
        const r = self.in.resources;
        const cal = &r.calendar;
        // the interval: from the start of the plan to well after its end
        var first = self.in.settings.start orelse self.in.settings.as_of;
        var last: ?day.Day = null;
        for (self.in.entries) |e| {
            if (e.start) |s| first = if (first) |f| @min(f, s) else s;
            if (e.finish) |f| last = if (last) |l| @max(l, f) else f;
        }
        const start = first orelse default_start;
        const end = @max(last orelse start, start) + 180;
        try self.out.print(a, "project skein {s} {s} - {s} {{\n", .{ try quoted(a, if (self.in.name.len > 0) self.in.name else "Skein"), &day.format(start), &day.format(end) });
        if (r.currency.len > 0) try self.out.print(a, "  currency {s}\n", .{try quoted(a, r.currency)});
        try self.out.print(a, "  dailyworkinghours {d}\n", .{cal.hours});
        try self.week(cal.workdays, cal.hours, "  ");
        // as of a day: projected from it, nothing new before it
        if (self.in.settings.as_of) |n| try self.out.print(a, "  now {s}\n  trackingscenario plan\n", .{&day.format(n)});
        if (self.in.settings.slot != 60) try self.out.print(a, "  timingresolution {d}min\n", .{self.in.settings.slot});
        try self.out.appendSlice(a, "  extend task {\n    text Skein \"Skein ID\"\n");
        for (self.in.works) |w| if (w.issue != null) break try self.out.appendSlice(a, "    text Issue \"Issue\"\n");
        try self.out.appendSlice(a, "  }\n");
        for (r.people) |p| if (!std.mem.eql(u8, try idOf(a, p.handle), p.handle)) break try self.out.appendSlice(a, "  extend resource {\n    text Login \"Login\"\n  }\n");
        try self.out.appendSlice(a, "}\n");
        self.marks[0] = self.out.items.len;
        for (cal.holidays) |h| try self.out.print(a, "\nleaves holiday \"Holiday\" {s} - {s}", .{ &day.format(h), &day.format(h + 1) });
        if (cal.holidays.len > 0) try self.out.append(a, '\n');
        for (r.accounts) |*acc| if (acc.parent == null) try self.account(acc, "");
        // at the top level, once its accounts are declared (#540)
        if (balance(r)) |b| try self.out.print(a, "\nbalance {s} {s}\n", .{ b[0], b[1] });
        for (r.people) |*p| try self.person(p);
        if (r.teams.len > 0) try self.note("teams, which are written as their members", .{});
        self.marks[1] = self.out.items.len;
        for (self.in.works, 0..) |*w, i| if (if (parentOf(w)) |p| Work.find(self.in.works, p) == null else true) try self.task(i, "");
        self.marks[2] = self.out.items.len;
        try self.out.appendSlice(a, "\ntaskreport plan \"plan\" {\n  formats html\n  columns bsi, name, start, end, effort, resources, chart\n}\n");
    }

    /// `workinghours`: the hours of each working day, from 9:00, and the days off
    fn week(self: *Writer, days: [7]bool, hours: f64, indent: []const u8) Error!void {
        const a = self.arena;
        const minutes: u32 = @intFromFloat(@round(@min(hours, 15) * 60));
        const until = 9 * 60 + minutes;
        var on: std.ArrayList([]const u8) = .empty;
        var off: std.ArrayList([]const u8) = .empty;
        for (days, values.day_names) |d, name| try (if (d) &on else &off).append(a, name);
        if (on.items.len > 0) try self.out.print(a, "{s}workinghours {s} 9:00 - {d}:{d:0>2}\n", .{ indent, try std.mem.join(a, ", ", on.items), until / 60, until % 60 });
        if (off.items.len > 0) try self.out.print(a, "{s}workinghours {s} off\n", .{ indent, try std.mem.join(a, ", ", off.items) });
    }

    fn account(self: *Writer, acc: *const accounts.Account, indent: []const u8) Error!void {
        const a = self.arena;
        try self.out.print(a, "\n{s}account {s} {s}", .{ indent, try idOf(a, acc.key), try quoted(a, if (acc.name.len > 0) acc.name else acc.key) });
        var open = false;
        if (acc.credits.len > 0) {
            try self.out.print(a, " {{\n{s}  credits ", .{indent});
            open = true;
            for (acc.credits, 0..) |c, i| try self.out.print(a, "{s}{s} {s} {d}", .{ if (i > 0) ", " else "", &day.format(c.on), try quoted(a, c.text), c.amount });
        }
        for (self.in.resources.accounts) |*c| if (c.parent) |p| if (std.mem.eql(u8, p, acc.key)) {
            if (!open) try self.out.appendSlice(a, " {");
            open = true;
            try self.account(c, try a.print("{s}  ", .{indent}));
        };
        if (open) try self.out.print(a, "\n{s}}}", .{indent});
        if (indent.len == 0) try self.out.append(a, '\n');
    }

    fn person(self: *Writer, p: *const Resources.Person) Error!void {
        const a = self.arena;
        const cal = &self.in.resources.calendar;
        try self.out.print(a, "\nresource {s} {s} {{\n", .{ try idOf(a, p.handle), try quoted(a, if (p.name.len > 0) p.name else p.handle) });
        // the handle the forge knows, where the ID is not it
        if (!std.mem.eql(u8, try idOf(a, p.handle), p.handle)) try self.out.print(a, "  Login {s}\n", .{try quoted(a, p.handle)});
        // TaskJuggler's rate is a day's
        if (p.rate) |rate| try self.out.print(a, "  rate {d}\n", .{rate * cal.hours});
        if (p.efficiency != 1) try self.out.print(a, "  efficiency {d}\n", .{p.efficiency});
        // a share of full time, or hours a week, as shorter working days
        var days_a_week: f64 = 0;
        for (p.calendar.workdays) |d| days_a_week += if (d) 1 else 0;
        const hours = if (p.weekly_hours) |h| (if (days_a_week > 0) h / days_a_week else 0) else p.share * cal.hours;
        if (!std.meta.eql(p.calendar.workdays, cal.workdays) or @abs(hours - cal.hours) > 1e-9) try self.week(p.calendar.workdays, hours, "  ");
        if (p.day_limit != null or p.week_limit != null or p.month_limit != null) {
            try self.out.appendSlice(a, "  limits {");
            for ([_]?f64{ p.day_limit, p.week_limit, p.month_limit }, [_][]const u8{ "dailymax", "weeklymax", "monthlymax" }) |l, name| if (l) |h| {
                try self.out.print(a, " {s} {d}h", .{ name, h });
            };
            try self.out.appendSlice(a, " }\n");
        }
        for (p.calendar.absences) |r| try self.out.print(a, "  leaves annual {s} - {s}\n", .{ &day.format(r.first), &day.format(r.last + 1) });
        if (p.periods.len > 0) try self.note("periods in which a person's week is another one ({s})", .{p.handle});
        try self.out.appendSlice(a, "}\n");
    }

    fn task(self: *Writer, i: usize, indent: []const u8) Error!void {
        const a = self.arena;
        const w = &self.in.works[i];
        const cal = &self.in.resources.calendar;
        const local = self.tj[i][if (std.mem.findScalarLast(u8, self.tj[i], '.')) |d| d + 1 else 0..];
        try self.out.print(a, "\n{s}task {s} {s} {{\n", .{ indent, local, try quoted(a, w.title()) });
        const in = try a.print("{s}  ", .{indent});
        try self.out.print(a, "{s}Skein {s}\n", .{ in, try quoted(a, w.id) });
        if (w.issue) |issue| try self.out.print(a, "{s}Issue {s}\n", .{ in, try quoted(a, issue) });
        if (w.isMilestone()) {
            try self.out.print(a, "{s}milestone\n", .{in});
        } else if (w.duration) |d| {
            try self.out.print(a, "{s}length {d}d\n", .{ in, d.wholeDays(cal) });
            if (w.estimate != null) try self.note("effort within a span: the span is written ({s})", .{w.id});
        } else if (w.estimate) |e| {
            try self.out.print(a, "{s}effort {d}h\n", .{ in, e.hours(cal) });
            if (w.remaining) |left| try self.out.print(a, "{s}effortleft {d}h\n", .{ in, left.hours(cal) });
        } else if (!self.hasChildren(w)) {
            // work with no size takes a day (#479)
            try self.out.print(a, "{s}length 1d\n", .{in});
        }
        if (w.remaining != null and (w.estimate == null or w.duration != null)) try self.note("effort left of work with no effort, or with a span ({s})", .{w.id});
        const mode = w.mode() orelse .float;
        if (mode == .fixed) {
            if (w.start) |s| try self.out.print(a, "{s}start {s}\n", .{ in, &day.format(s) });
            if (w.finish) |fin| if (w.duration == null and w.estimate == null) try self.out.print(a, "{s}end {s}\n", .{ in, &day.format(fin + 1) });
        }
        if (mode == .late) try self.out.print(a, "{s}scheduling alap\n", .{in});
        if (w.priority != Work.default_priority) try self.out.print(a, "{s}priority {d}\n", .{ in, w.priority });
        // tj3 reads no lead (#461): it is left out
        const lag: u32 = if (w.lag.value < 0) 0 else w.lag.wholeDays(cal);
        if (w.lag.value < 0 and (w.after.len > 0 or w.bounds.len > 0)) try self.note("leads, which tj3 cannot read, so it schedules the work after what it depends on ({s})", .{w.id});
        for (w.after) |id| {
            const j = indexOf(self.in.works, id) orelse continue;
            try self.out.print(a, "{s}depends {s}", .{ in, self.tj[j] });
            if (lag > 0) try self.out.print(a, " {{ gaplength {d}d }}", .{lag});
            try self.out.append(a, '\n');
        }
        // a milestone follows the work that belongs to it
        for (self.in.works, 0..) |*other, j| if (other.milestone) |m| if (std.mem.eql(u8, m, w.id)) {
            try self.out.print(a, "{s}depends {s}\n", .{ in, self.tj[j] });
        };
        if (w.milestone) |m| if (indexOf(self.in.works, m) == null) try self.note("milestones that are no work ({s} of {s})", .{ m, w.id });
        for (w.bounds) |b| {
            const j = indexOf(self.in.works, b.target) orelse continue;
            if (b.kind == .start_to_start) {
                try self.out.print(a, "{s}depends {s} {{ onstart", .{ in, self.tj[j] });
                if (lag > 0) try self.out.print(a, " gaplength {d}d", .{lag});
                try self.out.appendSlice(a, " }\n");
            } else try self.note("dependencies finish to finish and start to finish ({s})", .{w.id});
        }
        try self.allocations(w, in);
        if (w.daily != null or w.weekly != null) {
            try self.out.print(a, "{s}limits {{", .{in});
            if (w.daily) |d| try self.out.print(a, " dailymax {d}h", .{d.hours(cal)});
            if (w.weekly) |d| try self.out.print(a, " weeklymax {d}h", .{d.hours(cal)});
            try self.out.appendSlice(a, " }\n");
        }
        if (w.account) |acc| try self.out.print(a, "{s}chargeset {s}\n", .{ in, try idOf(a, acc) });
        if (w.start_charge) |c| if (accounts.money(c)) |m| try self.out.print(a, "{s}charge {d} onstart\n", .{ in, m });
        if (w.finish_charge) |c| if (accounts.money(c)) |m| try self.out.print(a, "{s}charge {d} onend\n", .{ in, m });
        for (self.in.works, 0..) |*child, j| if (parentOf(child)) |p| if (std.mem.eql(u8, p, w.id)) try self.task(j, in);
        try self.out.print(a, "{s}}}\n", .{indent});
    }

    /// `allocate`: a person, each member of a team, and alternatives
    fn allocations(self: *Writer, w: *const Work, in: []const u8) Error!void {
        const a = self.arena;
        const r = self.in.resources;
        for (w.assignees) |written| {
            var names: std.ArrayList([]const u8) = .empty;
            var names_written = std.mem.splitScalar(u8, written, '|');
            while (names_written.next()) |raw| {
                const name = std.mem.trim(u8, raw, " ");
                if (r.person(name) != null) {
                    try names.append(a, name);
                } else if (r.team(name)) |t| {
                    try names.appendSlice(a, t.members);
                } else try self.note("assignees who are not among the people ({s} of {s})", .{ name, w.id });
            }
            if (names.items.len == 0) continue;
            const alternatives = std.mem.findScalar(u8, written, '|') != null;
            if (!alternatives) {
                for (names.items) |n| try self.out.print(a, "{s}allocate {s}\n", .{ in, try idOf(a, n) });
                continue;
            }
            try self.out.print(a, "{s}allocate {s}", .{ in, try idOf(a, names.items[0]) });
            if (names.items.len > 1) {
                try self.out.appendSlice(a, " { alternative ");
                for (names.items[1..], 0..) |n, k| try self.out.print(a, "{s}{s}", .{ if (k > 0) ", " else "", try idOf(a, n) });
                const select = self.in.settings.select;
                if (select != .least_asked) try self.out.print(a, " select {s}", .{select.taskJuggler()});
                try self.out.appendSlice(a, " }");
            }
            try self.out.append(a, '\n');
        }
    }

    fn hasChildren(self: *const Writer, w: *const Work) bool {
        for (self.in.works) |*other| if (parentOf(other)) |p| if (std.mem.eql(u8, p, w.id)) return true;
        return false;
    }
};

/// The two accounts of `balance`: one top account of cost and one of
/// income, when the tree has just those
fn balance(r: *const Resources) ?[2][]const u8 {
    var cost: ?[]const u8 = null;
    var income: ?[]const u8 = null;
    for (r.accounts) |*acc| {
        if (acc.parent != null) continue;
        const slot = if (acc.revenue) &income else &cost;
        if (slot.* != null) return null;
        slot.* = acc.key;
    }
    return .{ cost orelse return null, income orelse return null };
}

/// Whether a sibling of `w` before it has the ID `id`
fn taken(works: []const Work, before: []const []const u8, w: Work, id: []const u8) bool {
    for (before, 0..) |other, j| {
        if (std.mem.eql(u8, other, id) and std.mem.eql(u8, parentOf(&w) orelse "", parentOf(&works[j]) orelse "")) return true;
    }
    return false;
}

fn parentOf(w: *const Work) ?[]const u8 {
    return if (w.parents.len > 0) w.parents[0] else null;
}

fn indexOf(works: []const Work, id: []const u8) ?usize {
    for (works, 0..) |w, i| if (std.mem.eql(u8, w.id, id)) return i;
    return null;
}

/// The first line of the item's text, else its ID
/// A string in TaskJuggler's double quotes, on one line
pub fn quoted(arena: std.mem.Allocator, s: []const u8) Error![]const u8 {
    const line = try arena.dupe(u8, s);
    std.mem.replaceScalar(u8, line, '\n', ' ');
    return string(arena, line);
}

/// A string in TaskJuggler's double quotes, its lines kept: `\"` is the one
/// escape, a backslash before anything else itself
pub fn string(arena: std.mem.Allocator, s: []const u8) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.append(arena, '"');
    for (s) |c| {
        if (c == '"') try out.append(arena, '\\');
        try out.append(arena, c);
    }
    try out.append(arena, '"');
    return out.items;
}

/// A handle or key as TaskJuggler's ID: letters, digits and `_`
pub fn idOf(arena: std.mem.Allocator, key: []const u8) Error![]const u8 {
    const out = try arena.dupe(u8, key);
    for (out) |*c| if (!std.ascii.isAlphanumeric(c.*) and c.* != '_') {
        c.* = '_';
    };
    return out;
}

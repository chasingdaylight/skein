//! The cells of a task or resource report (#482): each column the manual
//! describes that Skein renders, of the schedule, in the report's period,
//! amounts in its `loadunit`, dates in its `timeformat`; an attribute of
//! the plan's own as written. Skein's own rules until #457 says what tj3
//! does: amounts with up to two decimals and the unit's letter (`2.5d`),
//! a week 5 working days, a month 21.73, a year 260.71; dates `%Y-%m-%d`
//! unless the report or the plan gives a format.

// cspell:ignore bsi wbs hierarchindex seqno effortdone effortleft minstart maxstart minend maxend loadunit longauto shortauto
const std = @import("std");

const Data = @import("Data.zig");
const Model = @import("../../taskjuggler/Model.zig");
const accounts = @import("accounts.zig");
const calendar = @import("calendar.zig");
const day = @import("../../planning/day.zig");
const report_model = @import("../../taskjuggler/report_model.zig");
const timeformat = @import("../../taskjuggler/timeformat.zig");

const Error = Data.Error;
const Report = report_model.Report;
const eql = std.mem.eql;

pub const Kind = Data.Kind;

/// What a cell is of: a task, a resource or an account, the one of the other kind its
/// row is under, and the days it counts
pub const Where = struct {
    kind: Kind,
    i: usize,
    scope: ?usize = null,
    days: ?Data.Days = null,
    /// how a list column's items are written
    list: List = .{},

    /// The hours booked in its days, of its scope too
    pub fn hours(self: Where, d: *const Data, days: ?Data.Days) f64 {
        return switch (self.kind) {
            .task => d.hours(self.i, self.scope, days, null),
            .resource => d.hours(self.scope, self.i, days, null),
            .account => 0,
        };
    }

    /// The hours booked in the slots from the minute `from` to before `to`
    pub fn hoursWithin(self: Where, d: *const Data, from: i64, to: i64) f64 {
        return switch (self.kind) {
            .task => d.hoursWithin(self.i, self.scope, from, to),
            .resource => d.hoursWithin(self.scope, self.i, from, to),
            .account => 0,
        };
    }
};

/// An item of a list column: a task or a resource
pub const Item = struct { kind: Kind, i: usize };

/// How a list column writes its items: `listtype`, and `listitem` as
/// each item's text; its name without one
pub const List = struct {
    type: enum { comma, bullets, numbered } = .comma,
    item: ?struct { ctx: *const anyopaque, text: *const fn (ctx: *const anyopaque, item: Item) Error![]const u8 } = null,
};

/// The items' texts, as `w.list` says
fn items(d: *const Data, w: Where, list: []const Item) Error![]const u8 {
    var texts: std.ArrayList([]const u8) = .empty;
    for (list) |x| try texts.append(d.arena, if (w.list.item) |f| try f.text(f.ctx, x) else switch (x.kind) {
        .task => d.model.tasks[x.i].name,
        .resource => d.model.resources[x.i].name,
        .account => d.model.accounts[x.i].name,
    });
    return joined(d.arena, w, texts.items);
}

/// `texts` one after another, as `w.list` says: by commas, else on lines, bulleted or numbered
fn joined(a: std.mem.Allocator, w: Where, texts: []const []const u8) Error![]const u8 {
    if (w.list.type == .comma) return std.mem.join(a, ", ", texts);
    var out: std.ArrayList(u8) = .empty;
    for (texts, 1..) |t, n| {
        if (n > 1) try out.appendSlice(a, "<br>");
        if (w.list.type == .bullets) try out.print(a, "\u{2022} {s}", .{t}) else try out.print(a, "{d}. {s}", .{ n, t });
    }
    return out.items;
}

/// The title of a column: its own, else its ID capitalized
pub fn title(a: std.mem.Allocator, c: report_model.Column) Error![]const u8 {
    if (c.title) |t| return t;
    const table = [_]struct { []const u8, []const u8 }{
        .{ "bsi", "WBS" },             .{ "wbs", "WBS" },                .{ "hierarchindex", "WBS" },
        .{ "id", "ID" },               .{ "seqno", "Seq. No." },         .{ "no", "No." },
        .{ "line", "Line No." },       .{ "effortdone", "Effort Done" }, .{ "effortleft", "Effort Left" },
        .{ "minstart", "Min. Start" }, .{ "maxstart", "Max. Start" },    .{ "minend", "Min. End" },
        .{ "maxend", "Max. End" },     .{ "completed", "Complete" },     .{ "freetime", "Free Time" },
    };
    for (table) |x| if (eql(u8, x[0], c.id)) return x[1];
    if (c.id.len == 0) return c.id;
    return a.print("{c}{s}", .{ std.ascii.toUpper(c.id[0]), c.id[1..] });
}

/// The days of the report's period; null for all
pub fn period(rep: *const Report) ?Data.Days {
    return calendar.daysOf(rep.start, rep.end);
}

/// The text of the cell of column `id` for `w`, on the report's row `no`
pub fn cell(d: *const Data, rep: *const Report, w: Where, no: usize, id: []const u8) Error![]const u8 {
    const a = d.arena;
    const kind = w.kind;
    const i = w.i;
    if (eql(u8, id, "no") or eql(u8, id, "line")) return a.print("{d}", .{no});
    if (eql(u8, id, "seqno")) return a.print("{d}", .{i + 1});
    if (eql(u8, id, "bsi") or eql(u8, id, "wbs") or eql(u8, id, "hierarchindex")) return bsi(d, kind, i);
    if (eql(u8, id, "scenario")) return d.model.scenario;
    // an account has no journal
    if (kind == .account) return accounts.cell(d, w, id);
    if (eql(u8, id, "journal")) return journal(d, rep, kind, i);
    if (eql(u8, id, "alert")) return alert(d, rep, kind, i);
    if (eql(u8, id, "effort")) return load(d, rep, w.hours(d, w.days));
    return switch (kind) {
        .task => taskCell(d, rep, w, id),
        .resource => resourceCell(d, rep, w, id),
        .account => accounts.cell(d, w, id),
    };
}

fn taskCell(d: *const Data, rep: *const Report, w: Where, id: []const u8) Error![]const u8 {
    const a = d.arena;
    const i = w.i;
    const t = &d.model.tasks[i];
    const e = d.entries[i];
    const days = w.days;
    if (eql(u8, id, "id")) return t.id;
    if (eql(u8, id, "name")) return t.name;
    if (eql(u8, id, "start")) return if (d.span(i)) |s| date(d, rep, s.start) else "";
    if (eql(u8, id, "end")) return if (d.span(i)) |s| date(d, rep, s.end) else "";
    if (eql(u8, id, "duration")) return if (d.span(i)) |s| amount(a, @as(f64, @floatFromInt(s.end - s.start)) / (24 * 60), "d") else "";
    if (eql(u8, id, "effortdone")) return load(d, rep, d.hours(i, w.scope, null, d.today()));
    if (eql(u8, id, "effortleft")) return load(d, rep, d.hours(i, w.scope, null, null) - d.hours(i, w.scope, null, d.today()));
    if (eql(u8, id, "complete") or eql(u8, id, "completed")) return if (complete(d, i)) |c| a.print("{d:.0}%", .{c}) else "";
    if (eql(u8, id, "resources")) {
        var list: std.ArrayList(Item) = .empty;
        for (d.model.resources, 0..) |r, ri| if (!d.model.isGroup(r.id) and d.hours(i, ri, days, null) > 0) try list.append(a, .{ .kind = .resource, .i = ri });
        return items(d, w, list.items);
    }
    if (eql(u8, id, "priority")) return a.print("{d}", .{t.priority orelse 500});
    if (eql(u8, id, "flags")) return joined(a, w, t.flags);
    if (eql(u8, id, "note")) return t.note;
    if (eql(u8, id, "scheduling")) return if (t.late) "alap" else "asap";
    if (eql(u8, id, "minstart")) return dayText(d, rep, t.min_start);
    if (eql(u8, id, "maxstart")) return dayText(d, rep, t.max_start);
    if (eql(u8, id, "minend")) return dayText(d, rep, t.min_end);
    if (eql(u8, id, "maxend")) return dayText(d, rep, t.max_end);
    if (eql(u8, id, "precursors")) {
        var list: std.ArrayList(Item) = .empty;
        for (t.depends) |dep| if (d.indexOf(.task, dep.target)) |j| try list.append(a, .{ .kind = .task, .i = j });
        return items(d, w, list.items);
    }
    if (eql(u8, id, "followers")) {
        var list: std.ArrayList(Item) = .empty;
        for (d.model.tasks, 0..) |other, j| for (other.depends) |dep| if (eql(u8, dep.target, t.id)) try list.append(a, .{ .kind = .task, .i = j });
        return items(d, w, list.items);
    }
    if (eql(u8, id, "cost")) {
        var sum: ?f64 = null;
        for (d.model.tasks, 0..) |_, j| if (d.taskUnder(j, i)) if (d.entries[j]) |x| if (x.cost) |c| {
            sum = (sum orelse 0) + c;
        };
        return if (sum) |s| a.print("{d:.2}", .{s}) else "";
    }
    if (eql(u8, id, "criticalness")) return if (e) |x| a.print("{d:.2}", .{x.criticalness}) else "";
    if (t.attribute(id)) |attr| return attr.value;
    return "";
}

fn resourceCell(d: *const Data, rep: *const Report, w: Where, id: []const u8) Error![]const u8 {
    const a = d.arena;
    const i = w.i;
    const r = &d.model.resources[i];
    const days = w.days;
    if (eql(u8, id, "id")) return r.id;
    if (eql(u8, id, "name")) return r.name;
    if (eql(u8, id, "rate")) return if (r.rate orelse d.model.rate) |x| a.print("{d:.2}", .{x}) else "";
    if (eql(u8, id, "efficiency")) return amount(a, r.efficiency orelse 1, "");
    if (eql(u8, id, "flags")) return joined(a, w, r.flags);
    if (eql(u8, id, "duties")) {
        var list: std.ArrayList(Item) = .empty;
        for (d.model.tasks, 0..) |_, ti| if (d.isLeaf(.task, ti) and d.hours(ti, i, days, null) > 0) try list.append(a, .{ .kind = .task, .i = ti });
        return items(d, w, list.items);
    }
    if (eql(u8, id, "freetime")) {
        const plan = d.plan orelse return "";
        var capacity: f64 = 0;
        const first = if (days) |x| x.first else d.model.start orelse return "";
        const last = if (days) |x| x.last else d.model.last orelse return "";
        for (plan.people, d.resource_of_person) |*person, of| {
            const ri = of orelse continue;
            if (!d.resourceUnder(ri, i)) continue;
            var at = first;
            while (at <= last) : (at += 1) capacity += person.capacity(at);
        }
        return load(d, rep, @max(0, capacity - d.hours(null, i, .{ .first = first, .last = last }, null)));
    }
    if (eql(u8, id, "cost")) {
        const plan = d.plan orelse return "";
        var sum: ?f64 = null;
        for (plan.bookings) |b| {
            const ri = d.resource_of_person[b.person] orelse continue;
            if (!d.resourceUnder(ri, i)) continue;
            if (days) |x| if (b.on < x.first or b.on > x.last) continue;
            const rate = plan.people[b.person].rate orelse continue;
            sum = (sum orelse 0) + rate * @as(f64, @floatFromInt(b.slots)) * plan.slot_hours;
        }
        return if (sum) |s| a.print("{d:.2}", .{s}) else "";
    }
    return "";
}

/// What share of the task is done as of today: of its hours, else of its days
pub fn complete(d: *const Data, i: usize) ?f64 {
    const total = d.hours(i, null, null, null);
    if (total > 0) return 100 * d.hours(i, null, null, d.today()) / total;
    const s = d.span(i) orelse return null;
    const now: i64 = @as(i64, d.today()) * 24 * 60;
    if (now >= s.end) return 100;
    if (now <= s.start or s.end <= s.start) return 0;
    return 100 * @as(f64, @floatFromInt(now - s.start)) / @as(f64, @floatFromInt(s.end - s.start));
}

/// `1.2.3`: its place among its siblings, and theirs up the tree
fn bsi(d: *const Data, kind: Kind, i: usize) Error![]const u8 {
    var parts: std.ArrayList(usize) = .empty;
    var at: ?usize = i;
    while (at) |x| {
        const parent = d.parentOf(kind, x);
        var n: usize = 0;
        for (0..x + 1) |j| {
            if (Data.sameParent(d.parentOf(kind, j), parent)) n += 1;
        }
        try parts.append(d.arena, n);
        at = if (parent) |p| d.indexOf(kind, p) else null;
        if (parts.items.len > d.count(kind)) break;
    }
    var out: std.ArrayList(u8) = .empty;
    var k = parts.items.len;
    while (k > 0) : (k -= 1) try out.print(d.arena, "{s}{d}", .{ if (k == parts.items.len) "" else ".", parts.items[k - 1] });
    return out.items;
}

/// Whether the journal entry `e` is of the task or resource `i`, or one under it
fn entryOf(d: *const Data, kind: Kind, i: usize, e: *const Model.Entry) bool {
    switch (kind) {
        .task => {
            const of = e.task orelse return false;
            const j = d.indexOf(.task, of) orelse return false;
            return d.taskUnder(j, i);
        },
        .resource => {
            const of = e.resource orelse return false;
            const j = d.indexOf(.resource, of) orelse return false;
            return d.resourceUnder(j, i);
        },
        .account => return false,
    }
}

/// The ID of the task or resource the entry is of
fn entrySubject(kind: Kind, e: *const Model.Entry) ?[]const u8 {
    return switch (kind) {
        .task => e.task,
        .resource => e.resource,
        .account => null,
    };
}

/// The last day the report shows the journal up to
fn lastDay(rep: *const Report) day.Day {
    return if (period(rep)) |p| p.last else std.math.maxInt(day.Day);
}

/// Its own journal entries up to the report's end: the date and headline of each
fn journal(d: *const Data, rep: *const Report, kind: Kind, i: usize) Error![]const u8 {
    var lines: std.ArrayList([]const u8) = .empty;
    const id = d.idOf(kind, i);
    for (d.model.journal) |*e| {
        const of = entrySubject(kind, e) orelse continue;
        if (!eql(u8, of, id) or e.day > lastDay(rep)) continue;
        try lines.append(d.arena, try d.arena.print("{s} {s}", .{ &day.format(e.day), e.headline }));
    }
    return std.mem.join(d.arena, "; ", lines.items);
}

/// Its alert level at the report's end: that of its latest entry when no
/// entry under it is later, else the greatest of the latest of each
fn alert(d: *const Data, rep: *const Report, kind: Kind, i: usize) Error![]const u8 {
    const levels = d.model.alert_levels;
    const id = d.idOf(kind, i);
    var own: ?*const Model.Entry = null;
    var latest_under: day.Day = std.math.minInt(day.Day);
    var greatest: usize = 0;
    for (d.model.journal) |*e| {
        if (e.day > lastDay(rep) or !entryOf(d, kind, i, e)) continue;
        const level = for (levels, 0..) |l, n| {
            if (eql(u8, l, e.alert)) break n;
        } else 0;
        const of = entrySubject(kind, e) orelse continue;
        if (eql(u8, of, id)) {
            if (if (own) |had| e.day >= had.day else true) own = e;
        } else latest_under = @max(latest_under, e.day);
        greatest = @max(greatest, level);
    }
    if (own) |o| if (o.day >= latest_under) return o.alert;
    return levels[greatest];
}

/// A date and time, in the report's format
fn date(d: *const Data, rep: *const Report, minutes: i64) Error![]const u8 {
    const fmt = rep.timeformat orelse d.model.timeformat orelse "%Y-%m-%d";
    return timeformat.format(d.arena, fmt, minutes * 60, 0);
}

fn dayText(d: *const Data, rep: *const Report, x: ?day.Day) Error![]const u8 {
    return if (x) |v| date(d, rep, @as(i64, v) * 24 * 60) else "";
}

/// `hours` in the report's `loadunit`
pub fn load(d: *const Data, rep: *const Report, hours: f64) Error![]const u8 {
    const per_day = d.model.hours_a_day;
    const days = hours / per_day;
    const u = rep.loadunit;
    // a trace's: days, without a unit
    if (u.len == 0) return amount(d.arena, days, "");
    if (eql(u8, u, "hours")) return amount(d.arena, hours, "h");
    if (eql(u8, u, "minutes")) return amount(d.arena, hours * 60, "min");
    if (eql(u8, u, "weeks")) return amount(d.arena, days / 5, "w");
    if (eql(u8, u, "months")) return amount(d.arena, days / 21.73, "m");
    if (eql(u8, u, "quarters")) return amount(d.arena, days / 65.18, "q");
    if (eql(u8, u, "years")) return amount(d.arena, days / 260.71, "y");
    if (eql(u8, u, "shortauto") or eql(u8, u, "longauto")) {
        const long = eql(u8, u, "longauto");
        if (hours < per_day) return amount(d.arena, hours, if (long) " hours" else "h");
        if (days < 5) return amount(d.arena, days, if (long) " days" else "d");
        if (days < 21.73) return amount(d.arena, days / 5, if (long) " weeks" else "w");
        if (days < 260.71) return amount(d.arena, days / 21.73, if (long) " months" else "m");
        return amount(d.arena, days / 260.71, if (long) " years" else "y");
    }
    return amount(d.arena, days, "d");
}

/// `x` with up to two decimals, then `unit`
fn amount(a: std.mem.Allocator, x: f64, unit: []const u8) Error![]const u8 {
    const text = try a.print("{d:.2}", .{x});
    const trimmed = if (std.mem.findScalar(u8, text, '.') != null) std.mem.trimEnd(u8, std.mem.trimEnd(u8, text, "0"), ".") else text;
    return a.print("{s}{s}", .{ trimmed, unit });
}

/// What a row is sorted by
pub const Key = union(enum) { number: f64, text: []const u8, none };

/// The value of column `by` for sorting the task or resource `i`
pub fn sortKey(d: *const Data, rep: *const Report, k: Kind, i: usize, by: []const u8) Key {
    if (eql(u8, by, "seqno") or eql(u8, by, "bsi") or eql(u8, by, "wbs") or eql(u8, by, "index")) return .{ .number = @floatFromInt(i) };
    if (k == .task) {
        if (eql(u8, by, "start")) return if (d.span(i)) |s| .{ .number = @floatFromInt(s.start) } else .none;
        if (eql(u8, by, "end")) return if (d.span(i)) |s| .{ .number = @floatFromInt(s.end) } else .none;
        if (eql(u8, by, "duration")) return if (d.span(i)) |s| .{ .number = @floatFromInt(s.end - s.start) } else .none;
        if (eql(u8, by, "effort")) return .{ .number = d.hours(i, null, period(rep), null) };
        if (eql(u8, by, "priority")) return .{ .number = @floatFromInt(d.model.tasks[i].priority orelse 500) };
        if (eql(u8, by, "criticalness")) return if (d.entries[i]) |e| .{ .number = e.criticalness } else .none;
        if (eql(u8, by, "complete")) return if (complete(d, i)) |c| .{ .number = c } else .none;
    } else if (k == .resource and eql(u8, by, "effort")) return .{ .number = d.hours(null, i, period(rep), null) };
    if (k == .account and eql(u8, by, "turnover")) return .{ .number = d.turnover(i, period(rep), null) };
    const text = cell(d, rep, .{ .kind = k, .i = i, .days = period(rep) }, 0, by) catch return .none;
    return if (text.len == 0) .none else .{ .text = text };
}

pub fn compare(x: Key, y: Key) std.math.Order {
    if (x == .none or y == .none) return if (x == .none and y == .none) .eq else if (x == .none) .gt else .lt;
    if (x == .number and y == .number) return std.math.order(x.number, y.number);
    if (x == .text and y == .text) return std.mem.order(u8, x.text, y.text);
    return .eq;
}

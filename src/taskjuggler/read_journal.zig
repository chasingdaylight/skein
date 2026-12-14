//! TaskJuggler's journal (#482): `journalentry` of the project, a task or a
//! resource, and the `status` of time sheets and status sheets, read as its
//! entries, in order of date. Skein's own rules until #457 says what tj3
//! does: a sheet's status is dated the last day of the sheet's period; in a
//! status sheet, a `task` inside another names the task under it when there
//! is one, else the task of that full ID; a time sheet's own status is of
//! its resource. Read only: nothing is written back to the plan.

const std = @import("std");

const Model = @import("Model.zig");
const Tree = @import("grammar/Tree.zig");
const Plan = @import("model/Plan.zig");
const day = @import("../planning/day.zig");
const read = @import("read.zig");
const values = @import("values.zig");

const Error = std.mem.Allocator.Error;
const eql = values.eql;
const Reader = read.Reader;

/// The journal of the plan, in `r.model.journal`; the import (`.own`) lists it as not taken
pub fn journal(r: *Reader) Error!void {
    var entries: std.ArrayList(Model.Entry) = .empty;
    for (r.plan.journal.items) |j| {
        if (r.taken == .own) {
            try r.skip(j.node.token, "the journal (journalentry)");
        } else try entry(r, &entries, j);
    }
    for (r.plan.others.items) |n| {
        const k = n.keyword.name();
        if (eql(k, "timesheet")) try timesheet(r, &entries, n) else if (eql(k, "statussheet")) {
            if (r.taken == .own) try r.skip(n.token, "status sheets") else try statussheet(r, &entries, n);
        }
    }
    std.mem.sort(Model.Entry, entries.items, {}, earlier);
    r.model.journal = entries.items;
}

fn earlier(_: void, a: Model.Entry, b: Model.Entry) bool {
    return a.day < b.day or (a.day == b.day and a.minute < b.minute);
}

/// `journalentry DATE "HEADLINE" { ... }`, of the property it is written in
fn entry(r: *Reader, out: *std.ArrayList(Model.Entry), j: Plan.Journal) Error!void {
    const n = j.node;
    const d = values.dateOf(n.values[0]) orelse return;
    var e: Model.Entry = .{ .day = d.day, .minute = values.minuteOf(n.values[0]) orelse 0, .headline = n.values[1].token.text, .alert = r.model.alert_levels[0], .file = n.token.at.file, .line = n.token.at.line };
    if (j.property) |i| {
        const p = r.plan.get(i);
        switch (p.kind) {
            .task => e.task = p.full_id,
            .resource => e.resource = p.id,
            .account, .shift, .report, .project => {},
        }
    }
    if (n.values.len > 2) try attributes(r, &e, n.values[2]);
    try out.append(r.arena, e);
}

/// The attributes of an entry or a status: alert, author, summary, details, flags
fn attributes(r: *Reader, e: *Model.Entry, v: Tree.Value) Error!void {
    if (v != .block) return;
    for (v.block) |*x| {
        const k = x.keyword.word;
        if (eql(k, "alert")) {
            e.alert = try level(r, x, x.values[0].token.text);
        } else if (eql(k, "author")) {
            e.author = x.values[0].token.text;
        } else if (eql(k, "summary")) {
            e.summary = x.values[0].token.text;
        } else if (eql(k, "details")) {
            e.details = x.values[0].token.text;
        } else if (eql(k, "flags")) {
            e.flags = try read.flagsOf(r.arena, e.flags, x.values[0]);
        }
    }
}

/// The alert level `name`, warned of when the plan has none of that name
fn level(r: *Reader, n: *const Tree.Node, name: []const u8) Error![]const u8 {
    for (r.model.alert_levels) |l| if (eql(l, name)) return name;
    try r.note(n, "skein_alert_level", "'{s}' is no alert level of the plan: it has {s}", .{ name, try std.mem.join(r.arena, ", ", r.model.alert_levels) });
    return name;
}

/// `status LEVEL "HEADLINE" { ... }` of a sheet, dated `at`, by `author`
fn status(r: *Reader, n: *const Tree.Node, at: day.Day, author: []const u8, source: Model.Entry.Source) Error!Model.Entry {
    var e: Model.Entry = .{ .day = at, .headline = n.values[1].token.text, .alert = try level(r, n, n.values[0].token.text), .author = author, .source = source, .file = n.token.at.file, .line = n.token.at.line };
    if (n.values.len > 2) try attributes(r, &e, n.values[2]);
    return e;
}

/// The last day of a sheet's period
fn lastDay(v: Tree.Value) ?day.Day {
    const period = values.momentsOf(v) orelse return null;
    return @intCast(@divFloor(period.to - 1, 24 * 60));
}

/// The statuses of a time sheet: its own, of its resource, and its tasks'
fn timesheet(r: *Reader, out: *std.ArrayList(Model.Entry), n: *const Tree.Node) Error!void {
    if (n.values[2] != .block) return;
    const who = n.values[0].token.text;
    const at = lastDay(n.values[1]) orelse return;
    for (n.values[2].block) |*x| {
        const k = x.keyword.word;
        if (eql(k, "status")) {
            if (r.taken == .own) {
                try r.skip(x.token, "a time sheet's status");
                continue;
            }
            var e = try status(r, x, at, who, .timesheet);
            e.resource = who;
            try out.append(r.arena, e);
        } else if (eql(k, "task") and x.values.len > 1 and x.values[1] == .block) {
            const task = x.values[0].token.text;
            if (r.plan.find(.task, task) == null) continue;
            for (x.values[1].block) |*s| if (eql(s.keyword.word, "status")) {
                if (r.taken == .own) {
                    try r.skip(s.token, "a time sheet's status");
                    continue;
                }
                var e = try status(r, s, at, who, .timesheet);
                e.task = task;
                try out.append(r.arena, e);
            };
        }
    }
}

/// `statussheet REPORTER PERIOD { task ID { status ... task ID { ... } } }`
fn statussheet(r: *Reader, out: *std.ArrayList(Model.Entry), n: *const Tree.Node) Error!void {
    if (n.values.len < 3 or n.values[2] != .block) return;
    const at = lastDay(n.values[1]) orelse return;
    for (n.values[2].block) |*t| try sheetTask(r, out, t, null, at, n.values[0].token.text);
}

fn sheetTask(r: *Reader, out: *std.ArrayList(Model.Entry), t: *const Tree.Node, outer: ?[]const u8, at: day.Day, reporter: []const u8) Error!void {
    if (!eql(t.keyword.word, "task")) return;
    const written = t.values[0].token.text;
    const task = try resolve(r, outer, written) orelse
        return r.note(t, "skein_sheet_task", "the status sheet of {s} names no task '{s}'", .{ reporter, written });
    if (t.values.len < 2 or t.values[1] != .block) return;
    for (t.values[1].block) |*x| {
        if (eql(x.keyword.word, "status")) {
            var e = try status(r, x, at, reporter, .statussheet);
            e.task = task;
            try out.append(r.arena, e);
        } else try sheetTask(r, out, x, task, at, reporter);
    }
}

/// The task under `outer` that `written` names, else the task of that full ID
fn resolve(r: *Reader, outer: ?[]const u8, written: []const u8) Error!?[]const u8 {
    if (outer) |o| {
        const under = try r.arena.print("{s}.{s}", .{ o, written });
        if (r.plan.find(.task, under) != null) return under;
    }
    return if (r.plan.find(.task, written) != null) written else null;
}

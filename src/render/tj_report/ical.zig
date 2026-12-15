//! An iCalendar report (#482; RFC 5545): `icalreport NAME` is written
//! to `reports/NAME.ics`. Each task its rows show (`hidetask`,
//! `rolluptask`, the period) is a to-do, from its start to its end with
//! how much of it is done, and an event over the same time unless
//! `novevents`; each journal entry of a task shown that `hidejournalentry`
//! does not hide is a journal entry related to the task's to-do. Skein's
//! own rules until #457 says what tj3 does: times are floating (the
//! plan's own clock), the stamp is `now`, and those booked to a task (less
//! those `hideresource` hides) are named in its description, as the plan
//! gives no addresses for attendees.

const std = @import("std");

const Data = @import("Data.zig");
const Tree = @import("../../taskjuggler/grammar/Tree.zig");
const columns = @import("columns.zig");
const day = @import("../../planning/day.zig");
const eval = @import("../../taskjuggler/eval.zig");
const report_model = @import("../../taskjuggler/report_model.zig");
const rows = @import("rows.zig");

const Error = Data.Error;
const Report = report_model.Report;
const eql = std.mem.eql;

/// The calendar of the report `rep`
pub fn write(d: *const Data, rep: *const Report) Error![]const u8 {
    const a = d.arena;
    var out: std.ArrayList(u8) = .empty;
    const project = if (d.model.id.len > 0) d.model.id else "skein";
    const stamp = try a.print("{s}T000000Z", .{try compact(a, d.today())});
    try line(a, &out, "BEGIN", "VCALENDAR");
    try line(a, &out, "VERSION", "2.0");
    try line(a, &out, "PRODID", "-//Skein//TaskJuggler report//EN");
    try line(a, &out, "X-WR-CALNAME", try text(a, if (d.model.name.len > 0) d.model.name else project));
    const period = columns.period(rep);
    for (try rows.of(d, rep, .task)) |r| {
        if (r.kind != .task) continue;
        const t = &d.model.tasks[r.index];
        const uid = try a.print("{s}@{s}", .{ t.id, project });
        const s = d.span(r.index);
        const description = try describe(d, rep, r.index);
        try line(a, &out, "BEGIN", "VTODO");
        try line(a, &out, "UID", uid);
        try line(a, &out, "DTSTAMP", stamp);
        try line(a, &out, "SUMMARY", try text(a, t.name));
        if (s) |x| {
            try line(a, &out, "DTSTART", try moment(a, x.start));
            try line(a, &out, "DUE", try moment(a, @max(x.end, x.start + 1)));
        }
        if (columns.complete(d, r.index)) |c| try line(a, &out, "PERCENT-COMPLETE", try a.print("{d:.0}", .{c}));
        if (description.len > 0) try line(a, &out, "DESCRIPTION", try text(a, description));
        try line(a, &out, "END", "VTODO");
        if (!rep.novevents) if (s) |x| {
            try line(a, &out, "BEGIN", "VEVENT");
            try line(a, &out, "UID", try a.print("{s}.event@{s}", .{ t.id, project }));
            try line(a, &out, "DTSTAMP", stamp);
            try line(a, &out, "SUMMARY", try text(a, t.name));
            try line(a, &out, "DTSTART", try moment(a, x.start));
            try line(a, &out, "DTEND", try moment(a, @max(x.end, x.start + 1)));
            if (description.len > 0) try line(a, &out, "DESCRIPTION", try text(a, description));
            try line(a, &out, "END", "VEVENT");
        };
        var n: usize = 0;
        for (d.model.journal) |*e| {
            const of = e.task orelse continue;
            if (!eql(u8, of, t.id)) continue;
            if (period) |p| if (e.day < p.first or e.day > p.last) continue;
            if (try hidden(rep.hidejournalentry, e.flags)) continue;
            n += 1;
            try line(a, &out, "BEGIN", "VJOURNAL");
            try line(a, &out, "UID", try a.print("{s}.journal{d}@{s}", .{ t.id, n, project }));
            try line(a, &out, "DTSTAMP", stamp);
            try line(a, &out, "DTSTART;VALUE=DATE", try compact(a, e.day));
            try line(a, &out, "SUMMARY", try text(a, e.headline));
            const body = std.mem.trim(u8, try a.print("{s}\n\n{s}", .{ e.summary, e.details }), " \n");
            if (body.len > 0) try line(a, &out, "DESCRIPTION", try text(a, body));
            try line(a, &out, "RELATED-TO", uid);
            try line(a, &out, "END", "VJOURNAL");
        }
    }
    try line(a, &out, "END", "VCALENDAR");
    return out.items;
}

/// The task's note, and who is booked to it in the report's period
fn describe(d: *const Data, rep: *const Report, i: usize) Error![]const u8 {
    const a = d.arena;
    var names: std.ArrayList([]const u8) = .empty;
    for (d.model.resources, 0..) |res, ri| {
        if (!d.isLeaf(.resource, ri) or d.hours(i, ri, columns.period(rep), null) <= 0) continue;
        if (try rows.isTrue(d, .resource, ri, rep.hideresource)) continue;
        try names.append(a, res.name);
    }
    const note = std.mem.trim(u8, d.model.tasks[i].note, " \n");
    if (names.items.len == 0) return note;
    const who = try a.print("Resources: {s}", .{try std.mem.join(a, ", ", names.items)});
    return if (note.len == 0) who else a.print("{s}\n\n{s}", .{ note, who });
}

/// Whether `hidejournalentry` hides an entry of the flags `flags`
fn hidden(expr: ?*const Tree.Expr, flags: []const []const u8) Error!bool {
    const e = expr orelse return false;
    const s: Flags = .{ .flags = flags };
    return switch (eval.truth(s.subject(), e)) {
        .truth => |t| t,
        .failed => false,
    };
}

/// What `hidejournalentry` sees of an entry: its flags
const Flags = struct {
    flags: []const []const u8,

    fn subject(self: *const Flags) eval.Subject {
        return .{ .ctx = self, .flag = flag, .attribute = none, .function = noFunction };
    }

    fn flag(ctx: *const anyopaque, name: []const u8) bool {
        const self: *const Flags = @ptrCast(@alignCast(ctx));
        for (self.flags) |f| if (eql(u8, f, name)) return true;
        return false;
    }

    fn none(_: *const anyopaque, _: []const u8, _: []const u8) ?eval.Value {
        return null;
    }

    fn noFunction(_: *const anyopaque, _: []const u8, _: []const Tree.Value) ?eval.Value {
        return null;
    }
};

/// `20270302`
fn compact(a: std.mem.Allocator, x: day.Day) Error![]const u8 {
    const c = day.civil(x);
    return a.print("{d:0>4}{d:0>2}{d:0>2}", .{ @as(u32, @intCast(c.year)), c.month, c.day });
}

/// Minutes from the epoch as a floating date and time: `20270302T090000`
fn moment(a: std.mem.Allocator, minutes: i64) Error![]const u8 {
    const of_day: i64 = @mod(minutes, 24 * 60);
    const date = try compact(a, @intCast(@divFloor(minutes, 24 * 60)));
    return a.print("{s}T{d:0>2}{d:0>2}00", .{ date, @as(u32, @intCast(@divFloor(of_day, 60))), @as(u32, @intCast(@mod(of_day, 60))) });
}

/// A text value, its backslashes, semicolons, commas and line breaks escaped
fn text(a: std.mem.Allocator, s: []const u8) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (s) |c| switch (c) {
        '\\', ';', ',' => {
            try out.append(a, '\\');
            try out.append(a, c);
        },
        '\n' => try out.appendSlice(a, "\\n"),
        '\r' => {},
        else => try out.append(a, c),
    };
    return out.items;
}

/// A content line, folded at 75 octets but within a character, ended by CRLF
fn line(a: std.mem.Allocator, out: *std.ArrayList(u8), name: []const u8, value: []const u8) Error!void {
    const whole = try a.print("{s}:{s}", .{ name, value });
    var rest = whole;
    var first = true;
    while (true) {
        const room: usize = if (first) 75 else 74;
        if (!first) try out.append(a, ' ');
        if (rest.len <= room) {
            try out.appendSlice(a, rest);
            break;
        }
        var cut = room;
        while (cut > 0 and rest[cut] & 0xC0 == 0x80) cut -= 1;
        try out.appendSlice(a, rest[0..cut]);
        try out.appendSlice(a, "\r\n");
        rest = rest[cut..];
        first = false;
    }
    try out.appendSlice(a, "\r\n");
}

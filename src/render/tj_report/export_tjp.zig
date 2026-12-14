//! An `export` as a TaskJuggler file (#607): the plan as scheduled, for
//! another project to include or a later run to take as input. What
//! `definitions` chooses is defined: the project's header (then the file
//! is a `.tjp`, else a `.tji`), the flags the rest uses, the resources
//! and the tasks; each task its rows show with its scheduled start and
//! end (a milestone its start), each resource only where `hideresource`
//! is written and false. What `taskattributes` and `resourceattributes`
//! choose comes with them, or, where they are not defined, in a
//! `supplement`; bookings are the schedule's, in the report's period, as
//! exact intervals. Skein's own rules until #457 says what tj3 does: all
//! three choose everything by default; the header has the project's
//! interval, `now`, currency, time zone, slot, day and week; bookings go
//! with the tasks, and with the resources only when the tasks have none.

const std = @import("std");

const Data = @import("Data.zig");
const bookings = @import("export_bookings.zig");
const columns = @import("columns.zig");
const day = @import("../../planning/day.zig");
const report_model = @import("../../taskjuggler/report_model.zig");
const rows = @import("rows.zig");
const tj_write = @import("../../taskjuggler/write.zig");

const Error = Data.Error;
const Report = report_model.Report;
const chooses = report_model.chooses;
const eql = std.mem.eql;

/// `.tjp` with the project's header, else `.tji`
pub fn extension(rep: *const Report) []const u8 {
    return if (chooses(rep.definitions, "project")) ".tjp" else ".tji";
}

/// The file of the export `rep`
pub fn write(d: *const Data, rep: *const Report) Error![]const u8 {
    var w: Writer = .{ .d = d, .rep = rep, .a = d.arena };
    return w.file();
}

const Writer = struct {
    d: *const Data,
    rep: *const Report,
    a: std.mem.Allocator,
    out: std.ArrayList(u8) = .empty,

    fn file(self: *Writer) Error![]const u8 {
        const rep = self.rep;
        try self.out.print(self.a, "# Written by Skein: the plan as scheduled, by its export '{s}'\n", .{rep.id});
        const tasks = try shown(self.d, rep, .task, true);
        const resources = try shown(self.d, rep, .resource, rep.hideresource != null);
        if (chooses(rep.definitions, "project")) try self.project();
        if (chooses(rep.definitions, "flags")) try self.flags(tasks, resources);
        const task_bookings = chooses(rep.taskattributes, "booking");
        const resource_bookings = chooses(rep.resourceattributes, "booking") and !task_bookings;
        if (chooses(rep.definitions, "resources")) {
            try self.tree(.resource, resources, resource_bookings);
        } else for (resources) |r| try self.supplement(.resource, r.index, resource_bookings);
        if (chooses(rep.definitions, "tasks")) {
            try self.tree(.task, tasks, task_bookings);
        } else for (tasks) |r| try self.supplement(.task, r.index, task_bookings);
        return self.out.items;
    }

    fn project(self: *Writer) Error!void {
        const m = self.d.model;
        const a = self.a;
        const first = m.start orelse return;
        const last = m.last orelse return;
        try self.out.print(a, "\nproject {s} {s} {s} - {s} {{\n", .{ if (m.id.len > 0) m.id else "skein", try tj_write.quoted(a, m.name), &day.format(first), &day.format(last + 1) });
        if (m.now) |n| try self.out.print(a, "  now {s}\n", .{try bookings.moment(a, @as(i64, n) * 24 * 60 + m.now_minute)});
        if (m.currency.len > 0) try self.out.print(a, "  currency {s}\n", .{try tj_write.quoted(a, m.currency)});
        if (m.timezone) |z| try self.out.print(a, "  timezone {s}\n", .{try tj_write.quoted(a, z)});
        if (m.slot != 60) try self.out.print(a, "  timingresolution {d}min\n", .{m.slot});
        if (m.hours_a_day != 8) try self.out.print(a, "  dailyworkinghours {d}\n", .{m.hours_a_day});
        try bookings.week(a, &self.out, &m.week, "  ");
        try self.out.appendSlice(a, "}\n");
        for (m.holidays) |h| try self.out.print(a, "leaves holiday \"Holiday\" {s} - {s}\n", .{ &day.format(h.first), &day.format(h.last + 1) });
    }

    /// The flags of what is written, in the order first met
    fn flags(self: *Writer, tasks: []const rows.Row, resources: []const rows.Row) Error!void {
        var all: std.ArrayList([]const u8) = .empty;
        for (tasks) |r| for (self.d.model.tasks[r.index].flags) |f| try addNew(self.a, &all, f);
        for (resources) |r| for (self.d.model.resources[r.index].flags) |f| try addNew(self.a, &all, f);
        if (all.items.len > 0) try self.out.print(self.a, "\nflags {s}\n", .{try std.mem.join(self.a, ", ", all.items)});
    }

    /// The rows as nested definitions
    fn tree(self: *Writer, kind: Data.Kind, list: []const rows.Row, with_bookings: bool) Error!void {
        const a = self.a;
        var open: usize = 0;
        for (list, 0..) |r, k| {
            while (open > r.level) : (open -= 1) try self.close(open - 1);
            if (r.level == 0) try self.out.append(a, '\n');
            const indent = try indentOf(a, r.level);
            const id = self.d.idOf(kind, r.index);
            const own = id[if (std.mem.findScalarLast(u8, id, '.')) |dot| dot + 1 else 0..];
            const name = if (kind == .task) self.d.model.tasks[r.index].name else self.d.model.resources[r.index].name;
            try self.out.print(a, "{s}{s} {s} {s} {{\n", .{ indent, @tagName(kind), own, try tj_write.quoted(a, name) });
            open = r.level + 1;
            const body = self.out.items.len;
            const parent = k + 1 < list.len and list[k + 1].level > r.level;
            if (kind == .task) try self.dates(r.index, r.level + 1, parent);
            if (kind == .resource) try self.resourceDefinition(r.index, r.level + 1);
            try self.attributes(kind, r.index, r.level + 1, with_bookings, parent);
            // nothing in it: no block
            if (self.out.items.len == body and !parent) {
                self.out.items.len = body - " {\n".len;
                try self.out.append(a, '\n');
                open = r.level;
            }
        }
        while (open > 0) : (open -= 1) try self.close(open - 1);
    }

    fn close(self: *Writer, level: usize) Error!void {
        try self.out.print(self.a, "{s}}}\n", .{try indentOf(self.a, level)});
    }

    /// A leaf task's scheduled start and end; a milestone's start
    fn dates(self: *Writer, i: usize, level: usize, container: bool) Error!void {
        if (container) return;
        const s = self.d.span(i) orelse return;
        const indent = try indentOf(self.a, level);
        if (s.end <= s.start) {
            try self.out.print(self.a, "{s}milestone\n{s}start {s}\n", .{ indent, indent, try bookings.moment(self.a, s.start) });
        } else try self.out.print(self.a, "{s}start {s}\n{s}end {s}\n", .{ indent, try bookings.moment(self.a, s.start), indent, try bookings.moment(self.a, s.end) });
    }

    fn resourceDefinition(self: *Writer, i: usize, level: usize) Error!void {
        const r = &self.d.model.resources[i];
        const indent = try indentOf(self.a, level);
        if (r.rate) |x| try self.out.print(self.a, "{s}rate {d}\n", .{ indent, x });
        if (r.efficiency) |x| try self.out.print(self.a, "{s}efficiency {d}\n", .{ indent, x });
    }

    /// `supplement task ID { ... }` with what the attributes choose, when there is any
    fn supplement(self: *Writer, kind: Data.Kind, i: usize, with_bookings: bool) Error!void {
        const mark = self.out.items.len;
        try self.attributes(kind, i, 1, with_bookings, !self.d.isLeaf(kind, i));
        if (self.out.items.len == mark) return;
        const body = try self.a.dupe(u8, self.out.items[mark..]);
        self.out.items.len = mark;
        try self.out.print(self.a, "\nsupplement {s} {s} {{\n{s}}}\n", .{ @tagName(kind), self.d.idOf(kind, i), body });
    }

    /// What the attributes choose; a container's completion is its tasks'
    fn attributes(self: *Writer, kind: Data.Kind, i: usize, level: usize, with_bookings: bool, container: bool) Error!void {
        const a = self.a;
        const indent = try indentOf(a, level);
        const rep = self.rep;
        if (kind == .resource) {
            const r = &self.d.model.resources[i];
            if (chooses(rep.definitions, "flags") and r.flags.len > 0) try self.out.print(a, "{s}flags {s}\n", .{ indent, try std.mem.join(a, ", ", r.flags) });
            if (chooses(rep.resourceattributes, "workinghours")) if (r.week) |*wk| try bookings.week(a, &self.out, wk, indent);
            if (chooses(rep.resourceattributes, "leaves")) for (r.absent) |x| try self.out.print(a, "{s}leaves annual {s} - {s}\n", .{ indent, &day.format(x.first), &day.format(x.last + 1) });
            if (with_bookings) try bookings.write(self.d, rep, &self.out, null, i, indent);
            return;
        }
        const t = &self.d.model.tasks[i];
        const ta = rep.taskattributes;
        if (chooses(ta, "depends")) for (t.depends) |dep| if (self.d.indexOf(.task, dep.target) != null) {
            try self.out.print(a, "{s}depends {s}\n", .{ indent, dep.target });
        };
        if (chooses(ta, "priority")) if (t.priority) |p| try self.out.print(a, "{s}priority {d}\n", .{ indent, p });
        if (chooses(ta, "flags") and t.flags.len > 0) try self.out.print(a, "{s}flags {s}\n", .{ indent, try std.mem.join(a, ", ", t.flags) });
        if (chooses(ta, "note") and t.note.len > 0) try self.out.print(a, "{s}note {s}\n", .{ indent, try tj_write.string(a, t.note) });
        if (chooses(ta, "complete") and !container) if (columns.complete(self.d, i)) |c| try self.out.print(a, "{s}complete {d:.0}\n", .{ indent, c });
        const bounds = [_]struct { []const u8, ?day.Day, day.Day }{
            .{ "minstart", t.min_start, 0 }, .{ "maxstart", t.max_start, 0 },
            // an end bound is its last day: written as the day after it
            .{ "minend", t.min_end, 1 },     .{ "maxend", t.max_end, 1 },
        };
        for (bounds) |b| if (chooses(ta, b[0])) if (b[1]) |x| try self.out.print(a, "{s}{s} {s}\n", .{ indent, b[0], &day.format(x + b[2]) });
        if (with_bookings) try bookings.write(self.d, rep, &self.out, i, null, indent);
    }
};

/// The rows of `kind` the export writes: none where `written` is false
fn shown(d: *const Data, rep: *const Report, kind: Data.Kind, written: bool) Error![]const rows.Row {
    if (!written) return &.{};
    var out: std.ArrayList(rows.Row) = .empty;
    for (try rows.of(d, rep, kind)) |r| if (r.kind == kind) try out.append(d.arena, r);
    return out.items;
}

fn addNew(a: std.mem.Allocator, list: *std.ArrayList([]const u8), s: []const u8) Error!void {
    for (list.items) |x| if (eql(u8, x, s)) return;
    try list.append(a, s);
}

fn indentOf(a: std.mem.Allocator, level: usize) Error![]const u8 {
    const out = try a.alloc(u8, level * 2);
    @memset(out, ' ');
    return out;
}

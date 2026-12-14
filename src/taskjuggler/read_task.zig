//! TaskJuggler's tasks, as read.zig reads them: the task tree, sizes,
//! fixed dates, dependencies with their gaps, allocations with their
//! alternatives, priority, scheduling, charges and limits.

// cspell:ignore alap onend
const std = @import("std");

const Model = @import("Model.zig");
const Tree = @import("grammar/Tree.zig");
const Property = @import("model/Property.zig");
const read = @import("read.zig");
const read_shifts = @import("read_shifts.zig");
const values = @import("values.zig");

const Error = std.mem.Allocator.Error;
const Reader = read.Reader;
const eql = values.eql;

pub fn task(self: *Reader, p: *const Property) Error!void {
    var t: Model.Task = .{
        .id = p.full_id,
        .name = p.name,
        .parent = if (p.parent) |i| self.plan.get(i).full_id else null,
        .file = p.token.at.file,
        .line = p.token.at.line,
    };
    var accounts: usize = 0;
    var attributes: std.ArrayList(Model.Attribute) = .empty;
    defer self.quiet = false;
    for (try self.taskNodes(p)) |w| {
        const n = w.node;
        self.quiet = w.inherited;
        const k = n.keyword.word;
        const v = n.values;
        if (eql(k, "effort") or eql(k, "length") or eql(k, "effortdone") or eql(k, "effortleft")) {
            const text = try values.amountText(self.arena, v[0]);
            if (text == null) {
                try self.skip(n.token, "amounts of working time in months or years");
            } else if (eql(k, "effort")) {
                t.effort = text;
            } else if (eql(k, "effortdone")) {
                t.effort_done = text;
            } else if (eql(k, "effortleft")) {
                t.effort_left = text;
            } else t.length = text;
        } else if (read_shifts.isShifts(k)) {
            t.shifts = try std.mem.concat(self.arena, values.Shift, &.{ t.shifts, try read_shifts.list(self, n) });
        } else if (eql(k, "duration")) {
            t.duration = values.calendarMinutes(v[0]);
        } else if (eql(k, "milestone")) {
            t.milestone = true;
        } else if (eql(k, "start")) {
            if (values.dateOf(v[0])) |d| t.start = d.day;
            t.start_minute = values.minuteOf(v[0]);
        } else if (eql(k, "end")) {
            t.last = values.lastDayOf(v[0]);
            t.end_minute = values.minuteOf(v[0]);
        } else if (eql(k, "minstart") or eql(k, "maxstart")) {
            const d = if (values.dateOf(v[0])) |x| x.day else null;
            if (eql(k, "minstart")) t.min_start = d else t.max_start = d;
        } else if (eql(k, "minend") or eql(k, "maxend")) {
            const d = values.lastDayOf(v[0]);
            if (eql(k, "minend")) t.min_end = d else t.max_end = d;
        } else if (eql(k, "priority")) {
            if (values.number(v[0])) |x| t.priority = @intFromFloat(std.math.clamp(x, 1, 1000));
        } else if (eql(k, "scheduling")) {
            t.late = eql(v[0].token.text, "alap");
        } else if (eql(k, "depends") or eql(k, "precedes")) {
            try dependencies(self, n, &t, if (w.inherited) self.writtenFor(p, n).full_id else t.id);
        } else if (eql(k, "allocate")) {
            try allocations(self, n, &t);
        } else if (eql(k, "chargeset")) {
            for (v[0].list) |item| {
                if (accounts == 0) t.account = item.group[0].token.text;
                accounts += 1;
            }
            if (accounts > 1) try self.skip(n.token, "a charge shared among accounts (the first is taken)");
        } else if (eql(k, "charge")) {
            const amount = values.number(v[0]);
            const mode = v[1].token.text;
            if (eql(mode, "onstart")) {
                t.start_charge = amount;
            } else if (eql(mode, "onend")) {
                t.end_charge = amount;
            } else try self.skip(n.token, "charges per day or per hour");
        } else if (eql(k, "limits")) {
            var limits: [2]?[]const u8 = .{ t.daily, t.weekly };
            try self.limits(n, .{ .hours = null, .text = &limits, .hours_a_day = self.model.hours_a_day });
            t.daily = limits[0];
            t.weekly = limits[1];
        } else if (eql(k, "flags")) {
            t.flags = try read.flagsOf(self.arena, t.flags, v[0]);
        } else if (eql(k, "fail") or eql(k, "warn")) {
            t.checks = try read.checkOf(self.arena, t.checks, n);
        } else if (eql(k, "booking")) {
            t.bookings = try std.mem.concat(self.arena, Model.Booking, &.{ t.bookings, try read.bookingsOf(self.arena, n, v[0].token.text) });
        } else if (eql(k, "note")) {
            t.note = v[0].token.text;
        } else if (read.isSkein(k)) {
            t.skein_id = v[0].token.text;
            t.skein_line = n.token.at.line;
        } else if (std.ascii.isUpper(k[0])) {
            // an attribute of the user's own: TaskJuggler's own are lowercase
            try attributes.append(self.arena, .{ .name = k, .value = v[0].token.text, .line = n.token.at.line });
        } else try self.skip(n.token, try self.arena.print("task {s}", .{k}));
    }
    t.attributes = attributes.items;
    t.unsized = p.children.items.len == 0 and !holdsAny(p, &.{ "effort", "length", "duration", "allocate" });
    try self.tasks.append(self.arena, t);
}

/// Whether `p` holds any of `words` in the first scenario, its own or inherited
fn holdsAny(p: *const Property, words: []const []const u8) bool {
    for (p.attrs.items) |a| if (a.scenario == null or a.scenario.? == 0) for (words) |w| if (eql(a.keyword.word, w)) return true;
    return false;
}

/// `depends a, !b { gaplength 2d }`, its references from the task `here`
/// it is written for; `precedes` is the same seen from the other task
fn dependencies(self: *Reader, n: *const Tree.Node, t: *Model.Task, here: []const u8) Error!void {
    for (n.values[0].list) |item| {
        const ref = item.group[0].token.text;
        var dep: Model.Dependency = .{ .target = try resolve(self.arena, here, ref) };
        if (item.group[1] == .block) for (item.group[1].block) |*s| {
            const k = s.keyword.word;
            if (eql(k, "gaplength") or eql(k, "gapduration")) {
                if (values.calendarDays(s.values[0])) |d| dep.gap = @intCast(@max(d, 0));
                if (eql(k, "gaplength")) {
                    dep.gap_length = try values.amountText(self.arena, s.values[0]);
                    if (dep.gap_length == null) try self.skip(s.token, "amounts of working time in months or years");
                } else dep.gap_duration = values.calendarMinutes(s.values[0]);
            } else if (eql(k, "onstart")) {
                dep.on_start = true;
            } else if (!eql(k, "onend")) try self.skip(s.token, try self.arena.print("depends {s}", .{k}));
        };
        if (eql(n.keyword.word, "precedes")) {
            // the other task depends on this one
            const other = dep.target;
            dep.target = t.id;
            try self.pending_precedes.append(self.arena, .{ .task = other, .dependency = dep });
        } else t.depends = try std.mem.concat(self.arena, Model.Dependency, &.{ t.depends, &.{dep} });
    }
}

/// The full ID a reference names from the task `here`: `!x` is a sibling,
/// each further `!` a level up; without one, from the top
pub fn resolve(arena: std.mem.Allocator, here: []const u8, ref: []const u8) Error![]const u8 {
    var bangs: usize = 0;
    while (bangs < ref.len and ref[bangs] == '!') bangs += 1;
    if (bangs == 0) return ref;
    var end = here.len;
    for (0..bangs) |_| end = std.mem.findScalarLast(u8, here[0..end], '.') orelse 0;
    const rest = ref[bangs..];
    if (end == 0) return rest;
    return arena.print("{s}.{s}", .{ here[0..end], rest });
}

/// `allocate ann, ben { alternative cy, dee persistent }`: each a
/// resource or alternatives, and what it says besides
fn allocations(self: *Reader, n: *const Tree.Node, t: *Model.Task) Error!void {
    var out: std.ArrayList([]const u8) = .empty;
    var options: std.ArrayList(Model.AllocateOptions) = .empty;
    for (n.values[0].list) |item| {
        var written: []const u8 = item.group[0].token.text;
        var how: Model.AllocateOptions = .{};
        if (item.group[1] == .block) for (item.group[1].block) |*s| {
            const k = s.keyword.word;
            if (eql(k, "alternative")) {
                for (s.values[0].list) |alt| written = try self.arena.print("{s}|{s}", .{ written, alt.group[0].token.text });
            } else if (eql(k, "persistent")) {
                how.persistent = true;
            } else if (eql(k, "mandatory")) {
                how.mandatory = true;
            } else if (eql(k, "select")) {
                how.select = s.values[0].token.text;
            } else if (read_shifts.isShifts(k)) {
                how.shifts = try std.mem.concat(self.arena, values.Shift, &.{ how.shifts, try read_shifts.list(self, s) });
            } else try self.skip(s.token, try self.arena.print("allocate {s}", .{k}));
        };
        try out.append(self.arena, written);
        try options.append(self.arena, how);
    }
    t.allocate = try std.mem.concat(self.arena, []const u8, &.{ t.allocate, out.items });
    t.allocate_options = try std.mem.concat(self.arena, Model.AllocateOptions, &.{ t.allocate_options, options.items });
}

test "references to other tasks: from the top, a sibling, a level up" {
    const testing = std.testing;
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqualStrings("a.b", try resolve(a, "x.y", "a.b"));
    try testing.expectEqualStrings("x.z", try resolve(a, "x.y", "!z"));
    try testing.expectEqualStrings("z", try resolve(a, "x.y", "!!z"));
    try testing.expectEqualStrings("z", try resolve(a, "y", "!z"));
}

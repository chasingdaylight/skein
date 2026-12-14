//! TaskJuggler's `fail` and `warn` (#567): each logical expression of the
//! plan's tasks and resources, evaluated on the schedule, reported when
//! it is true; under tj3's IDs.

// cspell:ignore isvalid isleaf istask isresource treelevel ischildof isdutyof isdependencyof isfeatureof isactive isongoing
const std = @import("std");

const Clock = @import("Clock.zig");
const Model = @import("../taskjuggler/Model.zig");
const Report = @import("../Report.zig");
const Tree = @import("../taskjuggler/grammar/Tree.zig");
const eval = @import("../taskjuggler/eval.zig");
const schedule = @import("schedule.zig");

const Error = std.mem.Allocator.Error;
const Value = eval.Value;
const eql = std.mem.eql;

/// Reports each check of `model`'s tasks and resources that is true on `entries`
pub fn run(arena: std.mem.Allocator, model: *const Model, entries: []const schedule.Entry, report: *Report) Error!void {
    const of_task = try arena.alloc(?*const schedule.Entry, model.tasks.len);
    @memset(of_task, null);
    for (entries) |*e| if (e.work.repo == null) if (e.work.item.task) |i| {
        of_task[i] = e;
    };
    for (model.tasks, 0..) |*t, i| {
        if (t.checks.len == 0) continue;
        const s: Task = .{ .arena = arena, .model = model, .entries = of_task, .i = i };
        for (t.checks) |c| try one(arena, report, c, s.subject(), t.skein_id orelse t.id, "task");
    }
    for (model.resources) |*r| {
        if (r.checks.len == 0) continue;
        const s: Resource = .{ .model = model, .entries = entries, .r = r };
        for (r.checks) |c| try one(arena, report, c, s.subject(), r.id, "resource");
    }
}

fn one(arena: std.mem.Allocator, report: *Report, c: Model.Check, s: eval.Subject, id: []const u8, comptime kind: []const u8) Error!void {
    const which = if (c.fail) "fail" else "warn";
    switch (eval.truth(s, c.expr)) {
        .truth => |yes| if (yes) {
            const text = try eval.text(arena, c.expr);
            if (c.fail) {
                try report.add(c.file, c.line, 1, "{s}: its fail check is true: {s} (" ++ kind ++ "_fail_check)", .{ id, text });
            } else try report.warn(c.file, c.line, 1, "{s}: its warn check is true: {s} (" ++ kind ++ "_warn_check)", .{ id, text });
        },
        .failed => |f| switch (f) {
            .unknown => |t| try report.warn(t.at.file, t.at.line, t.at.column, "Skein does not act on this yet: '{s}' in a {s} check", .{ t.text, which }),
            .mismatch => |t| try report.add(t.at.file, t.at.line, t.at.column, "{s}: its {s} check compares values of two kinds with '{s}'", .{ id, which, t.text }),
            .unset => |t| try report.add(t.at.file, t.at.line, t.at.column, "{s}: its {s} check compares a value that is not set with '{s}': test it with isvalid() first", .{ id, which, t.text }),
        },
    }
}

/// An argument naming a property: its text
fn idArg(args: []const Tree.Value, i: usize) ?[]const u8 {
    if (i >= args.len or args[i] != .token) return null;
    return args[i].token.text;
}

/// Whether the argument `i` names the scenario Skein schedules; null for another
fn scheduled(model: *const Model, args: []const Tree.Value, i: usize) ?void {
    const s = idArg(args, i) orelse return null;
    if (!eql(u8, s, model.scenario)) return null;
}

/// `isvalid(plan.maxend)`: whether the attribute has a value
fn isValid(s: eval.Subject, args: []const Tree.Value) ?Value {
    if (args.len != 1) return null;
    const v = eval.operandOf(s, args[0]) orelse return null;
    return .{ .truth = v != .unset };
}

fn under(inner: []const u8, outer: []const u8) bool {
    return inner.len > outer.len and std.mem.startsWith(u8, inner, outer) and inner[outer.len] == '.';
}

const Task = struct {
    arena: std.mem.Allocator,
    model: *const Model,
    entries: []const ?*const schedule.Entry,
    i: usize,

    fn subject(self: *const Task) eval.Subject {
        return .{ .ctx = self, .flag = flag, .attribute = attribute, .function = function };
    }

    fn of(ctx: *const anyopaque) *const Task {
        return @ptrCast(@alignCast(ctx));
    }

    fn flag(ctx: *const anyopaque, name: []const u8) bool {
        const self = of(ctx);
        for (self.model.tasks[self.i].flags) |f| if (eql(u8, f, name)) return true;
        return false;
    }

    fn attribute(ctx: *const anyopaque, scenario: []const u8, name: []const u8) ?Value {
        const self = of(ctx);
        if (!eql(u8, scenario, self.model.scenario)) return null;
        const t = &self.model.tasks[self.i];
        const e = self.entries[self.i];
        if (eql(u8, name, "start")) return moment(if (e) |x| x.startMoment() else null);
        if (eql(u8, name, "end")) return moment(if (e) |x| x.endMoment() else null);
        if (eql(u8, name, "minstart")) return moment(if (t.min_start) |d| Clock.at(d, 0) else null);
        if (eql(u8, name, "maxstart")) return moment(if (t.max_start) |d| Clock.at(d, 0) else null);
        // an end bound is its last day: the end is the moment after it
        if (eql(u8, name, "minend")) return moment(if (t.min_end) |d| Clock.at(d + 1, 0) else null);
        if (eql(u8, name, "maxend")) return moment(if (t.max_end) |d| Clock.at(d + 1, 0) else null);
        if (eql(u8, name, "priority")) return .{ .number = @floatFromInt(t.priority orelse 500) };
        return null;
    }

    fn moment(m: ?Clock.Moment) Value {
        return if (m) |x| .{ .date = x } else .unset;
    }

    fn function(ctx: *const anyopaque, name: []const u8, args: []const Tree.Value) ?Value {
        const self = of(ctx);
        const tasks = self.model.tasks;
        const t = &tasks[self.i];
        const e = self.entries[self.i];
        if (eql(u8, name, "istask")) return .{ .truth = true };
        if (eql(u8, name, "isresource")) return .{ .truth = false };
        if (eql(u8, name, "isleaf")) {
            for (tasks) |c| if (c.parent) |p| if (eql(u8, p, t.id)) return .{ .truth = false };
            return .{ .truth = true };
        }
        if (eql(u8, name, "treelevel")) return .{ .number = @floatFromInt(std.mem.countScalar(u8, t.id, '.') + 1) };
        if (eql(u8, name, "ischildof")) return .{ .truth = under(t.id, idArg(args, 0) orelse return null) };
        if (eql(u8, name, "isvalid")) return isValid(self.subject(), args);
        if (eql(u8, name, "isactive")) {
            scheduled(self.model, args, 0) orelse return null;
            return .{ .truth = if (e) |x| x.hours > 0 else false };
        }
        if (eql(u8, name, "isongoing")) {
            scheduled(self.model, args, 0) orelse return null;
            return .{ .truth = if (e) |x| x.start != null else false };
        }
        if (eql(u8, name, "isdutyof")) {
            const who = self.model.handle(idArg(args, 0) orelse return null);
            scheduled(self.model, args, 1) orelse return null;
            const x = e orelse return .{ .truth = false };
            for (x.booked) |b| if (eql(u8, b.handle, who) and b.hours > 0) return .{ .truth = true };
            return .{ .truth = false };
        }
        if (eql(u8, name, "isdependencyof")) {
            const target = idArg(args, 0) orelse return null;
            scheduled(self.model, args, 1) orelse return null;
            const distance: usize = if (args.len > 2 and args[2] == .token and args[2].token.kind == .integer) @intCast(@max(args[2].token.value.integer, 0)) else 0;
            return .{ .truth = self.dependsOn(target, distance) };
        }
        if (eql(u8, name, "isfeatureof")) {
            const target = idArg(args, 0) orelse return null;
            scheduled(self.model, args, 1) orelse return null;
            for (tasks) |*c| {
                if (!eql(u8, c.id, t.id) and !under(c.id, t.id)) continue;
                for (c.depends) |d| if (eql(u8, d.target, target) or under(d.target, target)) return .{ .truth = true };
            }
            return .{ .truth = false };
        }
        return null;
    }

    /// Whether the task depends on `target`, at most `distance` steps away; 0 for any
    fn dependsOn(self: *const Task, target: []const u8, distance: usize) bool {
        const tasks = self.model.tasks;
        var frontier: std.ArrayList([]const u8) = .empty;
        var next: std.ArrayList([]const u8) = .empty;
        const a = self.arena;
        frontier.append(a, tasks[self.i].id) catch return false;
        var step: usize = 0;
        while (frontier.items.len > 0 and (distance == 0 or step < distance)) : (step += 1) {
            next.clearRetainingCapacity();
            for (frontier.items) |id| for (tasks) |*c| if (eql(u8, c.id, id)) for (c.depends) |d| {
                if (eql(u8, d.target, target)) return true;
                next.append(a, d.target) catch return false;
            };
            std.mem.swap(std.ArrayList([]const u8), &frontier, &next);
            if (step > tasks.len) break;
        }
        return false;
    }
};

const Resource = struct {
    model: *const Model,
    entries: []const schedule.Entry,
    r: *const Model.Resource,

    fn subject(self: *const Resource) eval.Subject {
        return .{ .ctx = self, .flag = flag, .attribute = attribute, .function = function };
    }

    fn of(ctx: *const anyopaque) *const Resource {
        return @ptrCast(@alignCast(ctx));
    }

    fn flag(ctx: *const anyopaque, name: []const u8) bool {
        for (of(ctx).r.flags) |f| if (eql(u8, f, name)) return true;
        return false;
    }

    fn attribute(ctx: *const anyopaque, scenario: []const u8, name: []const u8) ?Value {
        const self = of(ctx);
        if (!eql(u8, scenario, self.model.scenario)) return null;
        if (eql(u8, name, "efficiency")) return .{ .number = self.r.efficiency orelse 1 };
        if (eql(u8, name, "rate")) return if (self.r.rate) |x| .{ .number = x } else .unset;
        return null;
    }

    fn function(ctx: *const anyopaque, name: []const u8, args: []const Tree.Value) ?Value {
        const self = of(ctx);
        const resources = self.model.resources;
        if (eql(u8, name, "istask")) return .{ .truth = false };
        if (eql(u8, name, "isresource")) return .{ .truth = true };
        if (eql(u8, name, "isleaf")) {
            for (resources) |c| if (c.parent) |p| if (eql(u8, p, self.r.id)) return .{ .truth = false };
            return .{ .truth = true };
        }
        if (eql(u8, name, "treelevel")) return .{ .number = @floatFromInt(self.ancestors(null) + 1) };
        if (eql(u8, name, "ischildof")) return .{ .truth = self.ancestors(idArg(args, 0) orelse return null) > 0 };
        if (eql(u8, name, "isvalid")) return isValid(self.subject(), args);
        if (eql(u8, name, "isactive")) {
            scheduled(self.model, args, 0) orelse return null;
            const who = self.model.handle(self.r.id);
            for (self.entries) |*e| for (e.booked) |b| if (eql(u8, b.handle, who) and b.hours > 0) return .{ .truth = true };
            return .{ .truth = false };
        }
        // of tasks only
        for ([_][]const u8{ "isdutyof", "isdependencyof", "isfeatureof", "isongoing" }) |w| if (eql(u8, name, w)) return .{ .truth = false };
        return null;
    }

    /// Its groups, up to `until` when given: how many; with `until`, 0
    /// when it is not among them
    fn ancestors(self: *const Resource, until: ?[]const u8) usize {
        var n: usize = 0;
        var at = self.r.parent;
        while (at) |p| {
            n += 1;
            if (until) |u| if (eql(u8, p, u)) return n;
            at = for (self.model.resources) |x| {
                if (eql(u8, x.id, p)) break x.parent;
            } else null;
            if (n > self.model.resources.len) break;
        }
        return if (until != null) 0 else n;
    }
};

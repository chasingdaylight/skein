//! TaskJuggler's `fail` and `warn` (#567): each logical expression of the
//! plan's tasks and resources, evaluated on the schedule, reported when
//! it is true; under tj3's IDs.

const std = @import("std");

const Model = @import("../taskjuggler/Model.zig");
const Report = @import("../Report.zig");
const eval = @import("../taskjuggler/eval.zig");
const schedule = @import("schedule.zig");
const subject = @import("tj_subject.zig");

const Error = std.mem.Allocator.Error;

/// Reports each check of `model`'s tasks and resources that is true on `entries`
pub fn run(arena: std.mem.Allocator, model: *const Model, entries: []const schedule.Entry, report: *Report) Error!void {
    const of_task = try subject.entriesOf(arena, model, entries);
    for (model.tasks, 0..) |*t, i| {
        if (t.checks.len == 0) continue;
        const s: subject.Task = .{ .arena = arena, .model = model, .entries = of_task, .i = i };
        for (t.checks) |c| try one(arena, report, c, s.subject(), t.skein_id orelse t.id, "task");
    }
    for (model.resources) |*r| {
        if (r.checks.len == 0) continue;
        const s: subject.Resource = .{ .model = model, .entries = entries, .r = r };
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

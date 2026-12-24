//! `skein/plan` for a work item that is a task of the plan (#480): a drag
//! in a planning view writes the task, as the plan's language has it. The
//! start is the task's `start`; the finish its `length` in working days,
//! or its `duration` in days of the calendar where it has one; an effort
//! or a milestone is not changed by a drag, and the drag says so. The
//! status of a task alone is its attribute `Status`; that of a work item
//! written in a document stays there.

const std = @import("std");
const Allocator = std.mem.Allocator;
const json = std.json;

const Item = @import("../graph/Item.zig");
const Schema = @import("../schema/Schema.zig");
const Server = @import("Server.zig");
const Workspace = @import("../commands/Workspace.zig");
const day = @import("../planning/day.zig");
const plan_task = @import("../edit/plan_task.zig");
const planning = @import("planning.zig");
const protocol = @import("protocol.zig");

const invalid = protocol.error_codes.invalid_params;

pub fn drag(s: *Server, a: Allocator, id: json.Value, ws: *Workspace, item: *const Item, t: *const Schema.ItemType, p: planning.PlanParams) Server.Error!void {
    if (p.status) |status| if (!Schema.names.contains(t.statuses, status)) return s.respondError(a, id, invalid, try a.print("skein: '{s}' is not a status of a '{s}'", .{ status, t.name }));
    var changed: usize = 0;
    if (p.start != null or p.finish != null or (p.status != null and item.inPlan())) {
        const o = switch (try plan_task.open(a, s.io, ws, item)) {
            .ok => |x| x,
            .refused => |why| return s.respondError(a, id, invalid, try a.print("skein: {s}", .{why})),
        };
        const values = switch (try valuesOf(s, a, ws, item, o, p)) {
            .ok => |v| v,
            .refused => |why| return s.respondError(a, id, invalid, try a.print("skein: {s}", .{why})),
        };
        const files = switch (try plan_task.edits(a, ws, o, values)) {
            .ok => |f| f,
            .refused => |why| return s.respondError(a, id, invalid, try a.print("skein: {s}", .{why})),
        };
        // the change is made in the files, so what the editor shows must be saved
        for (files) |f| if (s.docs.get(try s.uriOf(a, ws, f.path))) |shown| {
            // zwanzig-disable-next-line swallowed-error -- a file not on disk is empty there
            const on_disk = ws.root.readFileAlloc(s.io, f.path, a, .limited(1 << 26)) catch "";
            if (!std.mem.eql(u8, on_disk, shown)) return s.respondError(a, id, invalid, try a.print("skein: save {s} first: the change is made in the file", .{f.path}));
        };
        if (try plan_task.write(a, s.io, ws, files)) |why| return s.respondError(a, id, invalid, try a.print("skein: {s}", .{why}));
        changed += values.len;
    }
    if (p.status) |status| if (!item.inPlan()) {
        var e: planning.Edit = .{ .s = s, .a = a, .ws = ws, .item = item };
        try e.status(status);
        if (e.failed) |message| return s.respondError(a, id, invalid, message);
        changed += e.changed;
    };
    try planning.done(s, a, id, ws, changed);
}

/// The task's attributes the drag sets
fn valuesOf(s: *Server, a: Allocator, ws: *Workspace, item: *const Item, o: plan_task.Opened, p: planning.PlanParams) Server.Error!plan_task.Result([]const plan_task.Value) {
    var values: std.ArrayList(plan_task.Value) = .empty;
    if (p.start) |text| {
        _ = day.parse(text) orelse return .{ .refused = try a.print("'{s}' is no date", .{text}) };
        try values.append(a, .{ .name = "start", .text = text });
    }
    if (p.finish) |text| {
        const finish = day.parse(text) orelse return .{ .refused = try a.print("'{s}' is no date", .{text}) };
        const start = (if (p.start) |st| day.parse(st) else null) orelse
            (if (try planning.datesOf(s, a, ws, item.id)) |d| d.start else null) orelse return .{ .refused = try a.print("{s} has no start", .{item.id}) };
        if (finish < start) return .{ .refused = "the finish is before the start" };
        if (plan_task.own(o.task, "milestone") != null) return .{ .refused = try a.print("{s} is a milestone, which takes no time", .{item.id}) };
        if (plan_task.own(o.task, "effort")) |n| return .{ .refused = try a.print("the size of {s} is its effort ({s}:{d}), which a drag does not change; change it there", .{ item.id, n.token.at.file, n.token.at.line }) };
        if (plan_task.own(o.task, "duration") != null) {
            try values.append(a, .{ .name = "duration", .text = try a.print("{d}d", .{finish - start + 1}) });
        } else {
            const resources = try planning.resourcesOf(s, a, ws);
            try values.append(a, .{ .name = "length", .text = try a.print("{d}d", .{resources.calendar.workingDays(start, finish)}) });
        }
    }
    if (p.status) |status| if (item.inPlan()) try values.append(a, .{ .name = "Status", .text = try plan_task.quoted(a, status) });
    return .{ .ok = values.items };
}

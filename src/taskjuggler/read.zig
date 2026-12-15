//! What a TaskJuggler plan (model/) means to Skein (Model.zig): the
//! project's interval, calendar and currency, its resources, accounts and
//! tasks. A property's own values are taken, and a task's inherited ones
//! too when asked (`Taken`), and of scenarios the one asked for, else the
//! first. A keyword Skein has no place for is listed, with how often and
//! where first, not dropped silently.

const std = @import("std");

const Message = @import("Message.zig");
const Model = @import("Model.zig");
const Token = @import("Token.zig");
const Tree = @import("grammar/Tree.zig");
const Plan = @import("model/Plan.zig");
const Property = @import("model/Property.zig");
const read_journal = @import("read_journal.zig");
const read_reports = @import("read_reports.zig");
const report_model = @import("report_model.zig");
const read_sheets = @import("read_sheets.zig");
const read_shifts = @import("read_shifts.zig");
const read_task = @import("read_task.zig");
const values = @import("values.zig");
const zones = @import("zones.zig");

const Error = std.mem.Allocator.Error;
const eql = values.eql;

/// Which values of a task are taken: those written for it, as the import
/// takes them, or those it inherits too, as the plan's schedule does
pub const Taken = enum { own, inherited };

/// What is read: which values, and of which scenario, by its ID (#481);
/// the first when none is named or the one named is not there
pub const How = struct { taken: Taken = .own, scenario: ?[]const u8 = null };

pub fn read(arena: std.mem.Allocator, plan: *Plan, how: How) Error!Model {
    const scenario = if (how.scenario) |id| plan.scenario(id) orelse 0 else 0;
    var r: Reader = .{ .arena = arena, .plan = plan, .taken = how.taken, .scenario = scenario };
    try r.project();
    try read_shifts.weeks(&r);
    var reports: std.ArrayList(report_model.Report) = .empty;
    const report_index = try arena.alloc(?u32, plan.properties.items.len);
    @memset(report_index, null);
    for (plan.properties.items, 0..) |*p, i| switch (p.kind) {
        .resource => try r.resource(p),
        .account => try r.account(p),
        .task => try read_task.task(&r, p),
        // the import takes no reports; the plan renders them (#482)
        .report => if (how.taken == .own) {
            if (p.parent == null) try r.skip(p.token, "reports");
        } else try read_reports.report(&r, p, &reports, report_index, @intCast(i)),
        .shift => {},
        .project => {},
    };
    for (plan.others.items) |n| if (eql(n.keyword.name(), "timesheet")) try read_sheets.timesheet(&r, n);
    for (r.pending_bookings.items) |x| for (r.tasks.items) |*t| if (eql(t.id, x.task)) {
        t.bookings = try std.mem.concat(arena, Model.Booking, &.{ t.bookings, &.{x.booking} });
    };
    try read_journal.journal(&r);
    for (r.pending_precedes.items) |x| for (r.tasks.items) |*t| if (eql(t.id, x.task)) {
        t.depends = try std.mem.concat(arena, Model.Dependency, &.{ t.depends, &.{x.dependency} });
    };
    // a milestone by itself, as tj3 makes one: unsized, placed at one end only
    for (r.tasks.items) |*t| if (t.unsized and !t.milestone) {
        t.milestone = if (t.late) t.start == null and t.depends.len == 0 else t.last == null;
    };
    for (r.revenue.items) |id| for (r.accounts.items) |*a| if (eql(a.id, id)) {
        a.revenue = true;
    };
    r.model.reports = reports.items;
    r.model.holidays = r.holidays.items;
    r.model.resources = r.resources.items;
    r.model.accounts = r.accounts.items;
    r.model.tasks = r.tasks.items;
    r.model.skipped = try r.skipped();
    r.model.messages = r.messages.items;
    return r.model;
}

/// The spans of a `booking` node, of `resource`, with its `overtime` and `sloppy`
pub fn bookingsOf(arena: std.mem.Allocator, n: *const Tree.Node, resource: []const u8) Error![]const Model.Booking {
    var how: Model.Booking = .{ .resource = resource, .from = 0, .to = 0, .file = n.token.at.file, .line = n.token.at.line };
    if (n.values.len > 2 and n.values[2] == .block) for (n.values[2].block) |s| {
        const x: u8 = if (values.number(s.values[0])) |f| @intFromFloat(std.math.clamp(f, 0, 9)) else 0;
        if (eql(s.keyword.word, "overtime")) how.overtime = x else if (eql(s.keyword.word, "sloppy")) how.sloppy = x;
    };
    var out: std.ArrayList(Model.Booking) = .empty;
    for (n.values[1].list) |item| {
        const g = item.group;
        const span = values.momentsOf(g[g.len - 1]) orelse continue;
        var b = how;
        b.from = span.from;
        b.to = span.to;
        try out.append(arena, b);
    }
    return out.items;
}

/// `flags a, b` added to `before`
pub fn flagsOf(arena: std.mem.Allocator, before: []const []const u8, v: Tree.Value) Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    try out.appendSlice(arena, before);
    if (v == .list) for (v.list) |item| {
        const t = if (item == .group) item.group[0].token else item.token;
        try out.append(arena, t.text);
    };
    return out.items;
}

/// The `fail` or `warn` `n` added to `before`
pub fn checkOf(arena: std.mem.Allocator, before: []const Model.Check, n: *const Tree.Node) Error![]const Model.Check {
    if (n.values[0] != .expression) return before;
    const c: Model.Check = .{ .fail = eql(n.keyword.word, "fail"), .expr = n.values[0].expression, .file = n.token.at.file, .line = n.token.at.line };
    return std.mem.concat(arena, Model.Check, &.{ before, &.{c} });
}

pub const Reader = struct {
    arena: std.mem.Allocator,
    plan: *Plan,
    taken: Taken = .own,
    /// the scenario read, by index
    scenario: u32 = 0,
    /// while an inherited value is read: what it skips was noted where it is written
    quiet: bool = false,
    model: Model = .{},
    holidays: std.ArrayList(values.Range) = .empty,
    resources: std.ArrayList(Model.Resource) = .empty,
    accounts: std.ArrayList(Model.Account) = .empty,
    tasks: std.ArrayList(Model.Task) = .empty,
    revenue: std.ArrayList([]const u8) = .empty,
    /// a resource's `booking`s, of tasks which may come later
    pending_bookings: std.ArrayList(struct { task: []const u8, booking: Model.Booking }) = .empty,
    /// `precedes`: dependencies of other tasks, which may come later
    pending_precedes: std.ArrayList(struct { task: []const u8, dependency: Model.Dependency }) = .empty,
    skips: std.array_hash_map.String(Model.Skip) = .empty,
    /// the files, in the order first met, for the order of what is skipped
    files: std.ArrayList([]const u8) = .empty,
    /// `timingresolution`, when written
    slot_set: ?u16 = null,
    /// the working hours of each shift, by its ID
    shift_weeks: std.StringHashMapUnmanaged(values.Week) = .empty,
    /// whether the plan names a `trackingscenario`
    tracking: bool = false,
    /// the warnings of what is read, as tj3's are given (read_sheets.zig)
    messages: std.ArrayList(Message) = .empty,

    /// Warns of `n`: `id` and the text
    pub fn note(self: *Reader, n: *const Tree.Node, id: []const u8, comptime fmt: []const u8, args: anytype) Error!void {
        try self.messages.append(self.arena, .{ .severity = .warning, .id = id, .at = n.token.at, .call = n.token.call, .text = try self.arena.print(fmt, args) });
    }

    /// Whether the scenario read takes the time sheets' work: the one
    /// `trackingscenario` names and those under it, else the first
    pub fn timeSheetsTaken(self: *const Reader) bool {
        return self.model.projection or (!self.tracking and self.scenario == 0);
    }

    /// Whether `a` holds a value of the scenario read: its own, one it
    /// inherits from the scenario above, or one of every scenario
    pub fn inScenario(self: *const Reader, a: Property.Attr) bool {
        return if (a.scenario) |s| s == self.scenario else true;
    }

    /// Notes what Skein does not take: `what`, written at `t`
    pub fn skip(self: *Reader, t: Token, what: []const u8) Error!void {
        if (self.quiet) return;
        const e = try self.skips.getOrPut(self.arena, what);
        if (!e.found_existing) {
            e.value_ptr.* = .{ .what = what, .count = 1, .file = t.at.file, .line = t.at.line };
            for (self.files.items) |f| {
                if (eql(f, t.at.file)) break;
            } else try self.files.append(self.arena, t.at.file);
            return;
        }
        const s = e.value_ptr;
        s.count += 1;
        if (eql(s.file, t.at.file) and t.at.line < s.line) s.line = t.at.line;
    }

    /// What was skipped, in the order of the text: by file as first met, then by line
    fn skipped(self: *Reader) Error![]const Model.Skip {
        const out = try self.arena.dupe(Model.Skip, self.skips.values());
        std.mem.sort(Model.Skip, out, self.files.items, before);
        return out;
    }

    fn before(files: []const []const u8, a: Model.Skip, b: Model.Skip) bool {
        if (!eql(a.file, b.file)) {
            for (files) |f| if (eql(f, a.file) or eql(f, b.file)) return eql(f, a.file);
        }
        return a.line < b.line;
    }

    /// The nodes written for `p` itself, not held by what it inherits from,
    /// of the scenario read or of all; for the import, which takes one
    /// scenario, those of the others noted as not taken
    pub fn own(self: *Reader, p: *const Property) Error![]const *const Tree.Node {
        const Set = std.AutoHashMapUnmanaged(*const Tree.Node, void);
        var inherited: Set = .empty;
        if (p != &self.plan.global) {
            const from: *const Property = if (p.parent) |i| self.plan.get(i) else &self.plan.global;
            for (from.attrs.items) |a| for (a.nodes) |n| try inherited.put(self.arena, n, {});
        }
        var seen: Set = .empty;
        var out: std.ArrayList(*const Tree.Node) = .empty;
        for (p.attrs.items) |a| if (self.inScenario(a)) for (a.nodes) |n| {
            if (inherited.contains(n) or (try seen.getOrPut(self.arena, n)).found_existing) continue;
            try out.append(self.arena, n);
        };
        if (self.taken == .own) for (p.attrs.items) |a| if (!self.inScenario(a) and !a.inherited) for (a.nodes) |n| {
            if (inherited.contains(n) or (try seen.getOrPut(self.arena, n)).found_existing) continue;
            try self.skip(n.token, "values of scenarios other than the first");
        };
        return out.items;
    }

    pub const Written = struct { node: *const Tree.Node, inherited: bool };

    /// The nodes of the task `p` that are taken: with `.inherited`, what
    /// it inherits first, then its own, which come after and so win
    pub fn taskNodes(self: *Reader, p: *const Property) Error![]const Written {
        const mine = try self.own(p);
        var out: std.ArrayList(Written) = .empty;
        if (self.taken == .inherited) {
            var taken: std.AutoHashMapUnmanaged(*const Tree.Node, void) = .empty;
            for (mine) |n| try taken.put(self.arena, n, {});
            for (p.attrs.items) |a| if (self.inScenario(a)) for (a.nodes) |n| {
                if ((try taken.getOrPut(self.arena, n)).found_existing) continue;
                try out.append(self.arena, .{ .node = n, .inherited = true });
            };
        }
        for (mine) |n| try out.append(self.arena, .{ .node = n, .inherited = false });
        return out.items;
    }

    /// The task an inherited `n` of `p` is written for: the furthest
    /// ancestor up to which each holds it
    pub fn writtenFor(self: *Reader, p: *const Property, n: *const Tree.Node) *const Property {
        var at = p;
        while (at.parent) |i| {
            const up = self.plan.get(i);
            if (!holds(up, n)) break;
            at = up;
        }
        return at;
    }

    fn holds(p: *const Property, n: *const Tree.Node) bool {
        for (p.attrs.items) |a| for (a.nodes) |x| if (x == n) return true;
        return false;
    }

    /// `project [ID] "NAME" ["VERSION"] INTERVAL { ... }`, and the top level
    fn project(self: *Reader) Error!void {
        if (self.plan.header) |h| {
            if (h.values[0] == .group) self.model.id = h.values[0].group[0].token.text;
            self.model.name = h.values[1].token.text;
            if (values.interval(h.values[3])) |range| {
                self.model.start = range.first;
                self.model.last = range.last;
            }
        }
        const scenarios = self.plan.scenarios.items;
        if (scenarios.len > 0) self.model.scenario = scenarios[self.scenario].id;
        // the plan's schedule takes each scenario (#481); the import one
        if (self.taken == .own) for (scenarios[@min(1, scenarios.len)..]) |s| if (s.token) |t| try self.skip(t, "scenarios other than the first");
        for (self.plan.others.items) |n| try self.other(n);
        for (try self.own(&self.plan.global)) |n| try self.global(n);
        self.model.slot = self.slot_set orelse zones.largestSlot(self.model.timezone);
    }

    /// An attribute of the project header or of the top level
    fn global(self: *Reader, n: *const Tree.Node) Error!void {
        const k = n.keyword.word;
        const v = n.values;
        if (eql(k, "currency")) {
            self.model.currency = v[0].token.text;
        } else if (eql(k, "flags")) {
            // declares the flags tasks and resources may have, which tj3 checks
        } else if (eql(k, "dailyworkinghours")) {
            self.model.hours_a_day = values.number(v[0]) orelse self.model.hours_a_day;
        } else if (eql(k, "workinghours")) {
            try values.workingHours(self.arena, n, &self.model.week);
        } else if (eql(k, "timingresolution") or eql(k, "timezone")) {
            // each gives the project the default working hours again (#545)
            self.model.week = values.default_week;
            if (eql(k, "timezone")) self.model.timezone = v[0].token.text else if (values.number(v[0])) |x| {
                self.slot_set = @intFromFloat(x);
            }
        } else if (eql(k, "now")) {
            if (values.dateOf(v[0])) |d| {
                self.model.now = d.day;
                self.model.now_minute = values.minuteOf(v[0]) orelse 0;
            }
        } else if (eql(k, "trackingscenario")) {
            self.tracking = true;
            // that scenario and those derived from it
            self.model.projection = if (self.plan.scenario(v[0].token.text)) |t| self.plan.derives(self.scenario, t) else false;
        } else if (eql(k, "rate")) {
            self.model.rate = values.number(v[0]);
        } else if (eql(k, "balance")) {
            // `balance COST REVENUE`: the second is of income
            const g = v[0].group;
            if (g.len == 2) try self.revenue.append(self.arena, g[1].token.text);
            self.model.balance = read_reports.balanceOf(v);
        } else if (eql(k, "leaves") or eql(k, "vacation")) {
            try self.holidays.appendSlice(self.arena, try leaves(self.arena, n));
        } else if (eql(k, "timeformat")) {
            self.model.timeformat = v[0].token.text;
        } else if (eql(k, "alertlevels")) {
            var levels: std.ArrayList([]const u8) = .empty;
            if (v[0] == .list) for (v[0].list) |item| {
                try levels.append(self.arena, if (item == .group) item.group[0].token.text else item.token.text);
            };
            if (levels.items.len > 0) self.model.alert_levels = levels.items;
        } else if (self.inHeader(n)) {
            try self.skip(n.token, try self.arena.print("project {s}", .{k}));
        } else try self.skip(n.token, k);
    }

    /// Whether `n` is written in the project header's block
    fn inHeader(self: *Reader, n: *const Tree.Node) bool {
        const h = self.plan.header orelse return false;
        const body = h.values[h.values.len - 1];
        if (body != .block) return false;
        const b = body.block;
        return b.len > 0 and @intFromPtr(n) >= @intFromPtr(&b[0]) and @intFromPtr(n) <= @intFromPtr(&b[b.len - 1]);
    }

    /// What belongs to no property: macros are expanded already; `extend`
    /// declares attributes of tasks, whose values are taken, and of
    /// resources, which are listed
    fn other(self: *Reader, n: *const Tree.Node) Error!void {
        const k = n.keyword.name();
        if (eql(k, "macro") or eql(k, "include.macro") or eql(k, "timesheet") or eql(k, "statussheet")) return;
        if (eql(k, "extend")) {
            if (eql(n.values[0].token.text, "task")) return;
            if (n.values[1] == .block) for (n.values[1].block) |d| {
                if (!eql(d.values[0].token.text, "Login")) try self.skip(d.token, "attributes of their own of resources (extend)");
            };
            return;
        }
        try self.skip(n.token, if (eql(k, "navigator")) "reports" else n.keyword.word);
    }

    fn resource(self: *Reader, p: *const Property) Error!void {
        var r: Model.Resource = .{ .id = p.id, .name = p.name, .parent = if (p.parent) |i| self.plan.get(i).id else null, .line = p.token.at.line };
        r.week = try self.weekOf(p);
        r.shifts = try read_shifts.of(self, p);
        for (try self.own(p)) |n| {
            const k = n.keyword.word;
            if (eql(k, "rate")) {
                r.rate = values.number(n.values[0]);
            } else if (eql(k, "efficiency")) {
                r.efficiency = values.number(n.values[0]);
            } else if (eql(k, "limits")) {
                try self.limits(n, .{ .hours = &r.limits, .text = null, .hours_a_day = self.model.hours_a_day });
            } else if (eql(k, "leaves") or eql(k, "vacation")) {
                r.absent = try std.mem.concat(self.arena, values.Range, &.{ r.absent, try leaves(self.arena, n) });
            } else if (eql(k, "workinghours") or read_shifts.isShifts(k)) {
                // in `weekOf` and `read_shifts.of`
            } else if (eql(k, "Login")) {
                r.login = n.values[0].token.text;
            } else if (eql(k, "flags")) {
                r.flags = try flagsOf(self.arena, r.flags, n.values[0]);
            } else if (eql(k, "booking")) {
                for (try bookingsOf(self.arena, n, p.id)) |b| try self.pending_bookings.append(self.arena, .{ .task = n.values[0].token.text, .booking = b });
            } else if (eql(k, "fail") or eql(k, "warn")) {
                r.checks = try checkOf(self.arena, r.checks, n);
            } else try self.skip(n.token, try self.arena.print("resource {s}", .{k}));
        }
        try self.resources.append(self.arena, r);
    }

    /// A resource's week: tj3 copies the project's (or its group's) where
    /// the resource is declared, and each `workinghours` of its own sets
    /// the days it names; null when nothing sets any (#554)
    pub fn weekOf(self: *Reader, p: *const Property) Error!?values.Week {
        var week = values.default_week;
        var any = false;
        for (p.attrs.items) |a| {
            if (!eql(a.keyword.word, "workinghours") or !self.inScenario(a)) continue;
            for (a.nodes) |n| try values.workingHours(self.arena, n, &week);
            any = any or a.nodes.len > 0;
        }
        return if (any) week else null;
    }

    fn account(self: *Reader, p: *const Property) Error!void {
        var credits: std.ArrayList(Model.Credit) = .empty;
        for (try self.own(p)) |n| {
            if (!eql(n.keyword.word, "credits")) {
                try self.skip(n.token, try self.arena.print("account {s}", .{n.keyword.word}));
                continue;
            }
            // `credits DATE "TEXT" AMOUNT, ...`
            for (n.values[0].list) |item| {
                const g = item.group;
                const on = values.dateOf(g[0]) orelse continue;
                try credits.append(self.arena, .{ .on = on.day, .text = g[1].token.text, .amount = values.number(g[2]) orelse continue });
            }
        }
        try self.accounts.append(self.arena, .{ .id = p.id, .name = p.name, .parent = if (p.parent) |i| self.plan.get(i).id else null, .credits = credits.items });
    }

    /// Where `limits` go: hours, for a resource; amounts as Skein writes
    /// them, for a task (daily and weekly)
    pub const LimitsOut = struct {
        hours: ?*[3]?f64,
        text: ?*[2]?[]const u8,
        hours_a_day: f64,
    };

    /// `limits { dailymax 6h weeklymax 30h }`
    pub fn limits(self: *Reader, n: *const Tree.Node, out: LimitsOut) Error!void {
        if (n.values[0] != .block) return;
        for (n.values[0].block) |*x| {
            const k = x.keyword.word;
            const known: ?usize = if (eql(k, "dailymax")) 0 else if (eql(k, "weeklymax")) 1 else if (eql(k, "monthlymax")) 2 else null;
            const which: usize = (if (known) |w| (if (x.values[1] == .block) null else w) else null) orelse {
                try self.skip(x.token, try self.arena.print("limits {s}", .{k}));
                continue;
            };
            if (out.hours) |h| h[which] = values.hoursOf(x.values[0], out.hours_a_day);
            if (out.text) |t| {
                if (which < 2) t[which] = try values.amountText(self.arena, x.values[0]) else try self.skip(x.token, "a task's monthly limit");
            }
        }
    }
};

/// `leaves annual DATE - DATE, sick DATE`, `vacation "NAME" DATE - DATE`:
/// the days, whatever the kind of leave
fn leaves(arena: std.mem.Allocator, n: *const Tree.Node) Error![]const values.Range {
    var out: std.ArrayList(values.Range) = .empty;
    const list = n.values[if (eql(n.keyword.word, "leaves")) 0 else 1];
    for (list.list) |item| {
        const g = item.group;
        if (values.interval(g[g.len - 1])) |r| try out.append(arena, r);
    }
    return out.items;
}

/// The attribute Skein's export keeps its IDs in, as written now or before #536
pub fn isSkein(id: []const u8) bool {
    return eql(id, "Skein") or eql(id, "skein");
}

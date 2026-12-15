//! Edits of a plan where its text is written: values, macro arguments,
//! refusals, attributes added in the file's own layout, included files.

// req: planning.tj.edit
const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;

const Parser = @import("../../grammar/Parser.zig");
const Plan = @import("../../model/Plan.zig");
const Tree = @import("../../grammar/Tree.zig");
const build = @import("../../model/build.zig");
const edit = @import("../edit.zig");

const files = [_][2][]const u8{
    .{ "inner.tji", "task deep \"Deep\" {\r\n  effort 1d # one day\r\n}\r\n" },
};

fn read(_: ?*anyopaque, _: Allocator, _: []const u8, name: []const u8) Parser.Error!?Parser.Loader.Loaded {
    for (files) |f| if (std.mem.eql(u8, f[0], name)) return .{ .path = f[0], .text = f[1] };
    return null;
}

const Fixture = struct {
    plan: *Plan,
    texts: edit.Texts = .empty,

    fn init(a: Allocator, text: []const u8) !Fixture {
        var f: Fixture = .{ .plan = try build.build(a, try Parser.parse(a, "p.tjp", text, .{ .loader = .{ .read = read } })) };
        try f.texts.put(a, "p.tjp", text);
        for (files) |x| try f.texts.put(a, x[0], x[1]);
        return f;
    }

    fn task(self: *Fixture, full_id: []const u8) !*const Tree.Node {
        return self.plan.get(self.plan.find(.task, full_id) orelse return error.TestUnexpectedNull).node orelse return error.TestUnexpectedNull;
    }

    /// The node of `word` written for the task
    fn attr(self: *Fixture, full_id: []const u8, word: []const u8) !*const Tree.Node {
        const p = self.plan.get(self.plan.find(.task, full_id) orelse return error.TestUnexpectedNull);
        for (p.attrs.items) |a| if (std.mem.eql(u8, a.keyword.word, word) and !a.inherited) return a.nodes[0];
        return error.TestUnexpectedNull;
    }

    /// The file the change is to, with it made
    fn made(self: *Fixture, a: Allocator, r: edit.Result) ![]const u8 {
        const c = r.change;
        return edit.apply(a, self.texts.get(c.file) orelse return error.TestUnexpectedNull, &.{c});
    }
};

const plan_text =
    \\project p "P" 2027-03-01 - 2027-06-30
    \\macro size [${1}]
    \\macro two [2d]
    \\# the work
    \\task a "A" {
    \\    effort 2d   # first guess
    \\    allocate ann
    \\}
    \\task b "B" { effort ${size "3d"} }
    \\task c "C" { effort ${two} }
    \\task d "D" { start 2027-03-01 +2w }
    \\task e "E"
    \\task f "F" { }
    \\task g "G" {
    \\    task h "H"
    \\}
    \\include "inner.tji" { taskprefix a }
    \\resource ann "Ann"
    \\
;

test "a value is changed where it is written, the rest of the file as it was" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var f = try Fixture.init(a, plan_text);
    const r = try edit.setValue(a, &f.texts, try f.attr("a", "effort"), "5d", false);
    try testing.expectEqualStrings("2d", r.change.was);
    const out = try f.made(a, r);
    try testing.expectEqualStrings(try std.mem.replaceOwned(u8, a, plan_text, "effort 2d   #", "effort 5d   #"), out);
}

test "a macro's argument is changed at the call; its body is refused" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var f = try Fixture.init(a, plan_text);
    const out = try f.made(a, try edit.setValue(a, &f.texts, try f.attr("b", "effort"), "4d", false));
    try testing.expect(std.mem.find(u8, out, "effort ${size \"4d\"}") != null);
    const refused = (try edit.setValue(a, &f.texts, try f.attr("c", "effort"), "4d", false)).refused.macro;
    try testing.expectEqualStrings("two", refused.name);
    try testing.expectEqual(@as(u32, 10), refused.call.line);
    // asked for, the call is replaced
    const forced = try f.made(a, try edit.setValue(a, &f.texts, try f.attr("c", "effort"), "4d", true));
    try testing.expect(std.mem.find(u8, forced, "task c \"C\" { effort 4d }") != null);
}

test "an expression is replaced only when asked" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var f = try Fixture.init(a, plan_text);
    const refused = (try edit.setValue(a, &f.texts, try f.attr("d", "start"), "2027-04-01", false)).refused.expression;
    try testing.expectEqualStrings("2027-03-01 +2w", refused.was);
    const out = try f.made(a, try edit.setValue(a, &f.texts, try f.attr("d", "start"), "2027-04-01", true));
    try testing.expect(std.mem.find(u8, out, "task d \"D\" { start 2027-04-01 }") != null);
}

test "an attribute is added after the last, in the layout of the file" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var f = try Fixture.init(a, plan_text);
    const cases = [_][2][]const u8{
        .{ "a", "    allocate ann\n    priority 600\n}" },
        .{ "b", "task b \"B\" { effort ${size \"3d\"} priority 600 }" },
        .{ "e", "task e \"E\" { priority 600 }" },
        .{ "f", "task f \"F\" { priority 600 }" },
        .{ "g", "task g \"G\" {\n    priority 600\n    task h" },
    };
    for (cases) |c| {
        const out = try f.made(a, try edit.addAttribute(a, &f.texts, try f.task(c[0]), "priority 600"));
        if (std.mem.find(u8, out, c[1]) == null) {
            std.debug.print("{s}:\n{s}\n", .{ c[0], out });
            return error.TestUnexpectedResult;
        }
    }
}

test "a task of an included file is changed in its file, its line endings kept" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var f = try Fixture.init(a, plan_text);
    const r = try edit.setValue(a, &f.texts, try f.attr("a.deep", "effort"), "2d", false);
    try testing.expectEqualStrings("inner.tji", r.change.file);
    try testing.expectEqualStrings("task deep \"Deep\" {\r\n  effort 2d # one day\r\n}\r\n", try f.made(a, r));
    const added = try f.made(a, try edit.addAttribute(a, &f.texts, try f.task("a.deep"), "priority 600"));
    try testing.expectEqualStrings("task deep \"Deep\" {\r\n  effort 1d # one day\r\n  priority 600\r\n}\r\n", added);
}

test "a task is added at the end of its parent's block, after the last at the top, or at the file's end" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const text = "project p \"P\" 2027-03-01 - 2027-06-30\r\ntask t \"T\" {\r\n  task x \"X\"\r\n  task y \"Y\" { depends !x }\r\n} # the end\r\n";
    var f = try Fixture.init(a, text);
    // a relative ID (`!x`) is one token of two written together
    try testing.expectEqualStrings("project p \"P\" 2027-03-01 - 2027-06-30\r\ntask t \"T\" {\r\n  task x \"X\"\r\n  task y \"Y\" { depends !x }\r\n  task z \"Z\"\r\n} # the end\r\n", try f.made(a, try edit.addChild(a, &f.texts, try f.task("t"), "task z \"Z\"")));
    const after = try edit.addAfter(a, &f.texts, try f.task("t"), "task u \"U\"");
    try testing.expectEqualStrings(text ++ "task u \"U\"\r\n", try f.made(a, after));
    try testing.expectEqual(6, edit.lineOf(&f.texts, after.change));
    try f.texts.put(a, "p.tjp", "project p \"P\" 2027-03-01 - 2027-06-30");
    try testing.expectEqualStrings("project p \"P\" 2027-03-01 - 2027-06-30\ntask u \"U\"\n", try f.made(a, try edit.addAtEnd(a, &f.texts, "p.tjp", "task u \"U\"")));
}

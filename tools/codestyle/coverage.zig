//! The coverage mode: what a Cobertura report (kcov's or zig-cov's) leaves
//! out. Zig compiles only what is referenced, so a file or a function with
//! no line in the report was never compiled into the tests, and no coverage
//! tool can show it.

const std = @import("std");
const Ast = std.zig.Ast;
const Allocator = std.mem.Allocator;
const xml = @import("skein").xml;

pub const Gap = struct {
    /// from 1
    line: usize,
    kind: Kind,
    /// the function's name; empty for a file
    name: []const u8,

    pub const Kind = enum {
        file,
        function,

        pub fn code(k: Kind) []const u8 {
            return switch (k) {
                .file => "CV001",
                .function => "CV002",
            };
        }
    };
};

/// The lines a Cobertura report lists for each file, hit or not, sorted;
/// a file's path is the report's first `<source>` joined to its `filename`,
/// with `/` for separators
pub const Report = struct {
    files: std.StringHashMapUnmanaged([]const u32) = .empty,

    /// The lines of `path`, relative to the project: the file whose path is
    /// `path` or ends with `/path`
    pub fn find(r: *const Report, path: []const u8) ?[]const u32 {
        if (r.files.get(path)) |lines| return lines;
        var it = r.files.iterator();
        while (it.next()) |e| {
            const k = e.key_ptr.*;
            if (k.len > path.len and std.mem.endsWith(u8, k, path) and k[k.len - path.len - 1] == '/') return e.value_ptr.*;
        }
        return null;
    }
};

pub const ReadError = xml.Error || error{NotCobertura};

/// The report in `text`, a Cobertura XML document
pub fn read(arena: Allocator, text: []const u8) ReadError!Report {
    var diag: xml.Diagnostic = .{};
    const root = try xml.parse(arena, text, &diag);
    if (!root.is("coverage")) return error.NotCobertura;
    var source: []const u8 = "";
    if (root.child("sources")) |sources| if (sources.child("source")) |s| {
        source = std.mem.trim(u8, try s.text(arena), " \t\r\n");
    };
    var lists: std.StringHashMapUnmanaged(std.ArrayList(u32)) = .empty;
    try classes(arena, root, source, &lists);
    var r: Report = .{};
    var it = lists.iterator();
    while (it.next()) |e| {
        const lines = e.value_ptr.items;
        std.mem.sort(u32, lines, {}, std.sort.asc(u32));
        try r.files.put(arena, e.key_ptr.*, lines);
    }
    return r;
}

fn classes(arena: Allocator, e: *const xml.Element, source: []const u8, out: *std.StringHashMapUnmanaged(std.ArrayList(u32))) Allocator.Error!void {
    for (e.content) |node| switch (node) {
        .text => {},
        .element => |child| {
            if (child.is("class")) {
                if (child.attribute("filename")) |name| {
                    const joined = if (source.len == 0 or std.Io.Dir.path.isAbsolutePosix(name)) name else try std.mem.concat(arena, u8, &.{ std.mem.trimEnd(u8, source, "/\\"), "/", name });
                    const path = try arena.dupe(u8, joined);
                    std.mem.replaceScalar(u8, path, '\\', '/');
                    const got = try out.getOrPut(arena, path);
                    if (!got.found_existing) got.value_ptr.* = .empty;
                    try lineNumbers(arena, child, got.value_ptr);
                    continue;
                }
            }
            try classes(arena, child, source, out);
        },
    };
}

fn lineNumbers(arena: Allocator, e: *const xml.Element, out: *std.ArrayList(u32)) Allocator.Error!void {
    for (e.content) |node| switch (node) {
        .text => {},
        .element => |child| {
            if (child.is("line")) {
                const number = child.attribute("number") orelse continue;
                try out.append(arena, std.fmt.parseInt(u32, number, 10) catch continue);
            } else try lineNumbers(arena, child, out);
        },
    };
}

/// What of the Zig file `source` the report leaves out: each function with
/// no reported line, or the whole file when `reported` is null and it has
/// such a function. Functions that return `type`, and inline functions of
/// compile-time parameters alone, run at compile time and are left alone, so
/// a file of types and tables alone is never reported.
pub fn gaps(a: Allocator, source: [:0]const u8, reported: ?[]const u32) Allocator.Error![]Gap {
    const found = try functionGaps(a, source, reported orelse &.{});
    if (reported != null or found.len == 0) return found;
    const whole = try a.alloc(Gap, 1);
    whole[0] = .{ .line = 1, .kind = .file, .name = "" };
    return whole;
}

fn functionGaps(a: Allocator, source: [:0]const u8, have: []const u32) Allocator.Error![]Gap {
    var out: std.ArrayList(Gap) = .empty;
    var tree = try Ast.parse(a, source, .{});
    defer tree.deinit(a);
    if (tree.errors.len > 0) return out.items;
    for (0..tree.nodes.len) |i| {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(i));
        if (tree.nodeTag(node) != .fn_decl) continue;
        var buf: [1]Ast.Node.Index = undefined;
        const proto = tree.fullFnProto(&buf, node) orelse continue;
        if (proto.ast.return_type.unwrap()) |rt| if (std.mem.eql(u8, tree.getNodeSource(rt), "type")) continue;
        if (atCompileTime(&tree, proto)) continue;
        const body = tree.nodeData(node).node_and_node[1];
        const first = lineOf(&tree, tree.firstToken(node));
        const last = lineOf(&tree, tree.lastToken(body));
        if (anyWithin(have, first, last)) continue;
        const name = if (proto.name_token) |t| tree.tokenSlice(t) else "(anonymous)";
        try out.append(a, .{ .line = first, .kind = .function, .name = name });
    }
    std.mem.sort(Gap, out.items, {}, struct {
        fn lt(_: void, x: Gap, y: Gap) bool {
            return x.line < y.line;
        }
    }.lt);
    return out.items;
}

/// Whether `proto` is an inline function whose parameters are all `comptime`
fn atCompileTime(tree: *const Ast, proto: Ast.full.FnProto) bool {
    const t = proto.extern_export_inline_token orelse return false;
    if (tree.tokenTag(t) != .keyword_inline) return false;
    var any = false;
    var it = proto.iterate(tree);
    while (it.next()) |param| {
        const c = param.comptime_noalias orelse return false;
        if (tree.tokenTag(c) != .keyword_comptime) return false;
        any = true;
    }
    return any;
}

fn lineOf(tree: *const Ast, token: Ast.TokenIndex) usize {
    return tree.tokenLocation(0, token).line + 1;
}

/// Whether sorted `have` holds a line from `first` to `last`
fn anyWithin(have: []const u32, first: usize, last: usize) bool {
    const at = std.sort.lowerBound(u32, have, first, struct {
        fn order(f: usize, x: u32) std.math.Order {
            return std.math.order(f, x);
        }
    }.order);
    return at < have.len and have[at] <= last;
}

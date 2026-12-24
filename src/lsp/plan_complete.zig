//! Completion in a TaskJuggler file (#480): at the start of a statement,
//! the keywords of the block the cursor is in, with the attributes
//! `extend` declares; after a keyword that names tasks, resources,
//! accounts or shifts, their IDs; after `${`, the macros. The block is
//! found in the text, its braces matched past strings, comments and macro
//! bodies, so that a file being written, not yet whole, still has one.

const std = @import("std");
const json = std.json;

const Context = @import("../taskjuggler/grammar/Context.zig");
const Part = @import("../taskjuggler/grammar/Part.zig").Part;
const Property = @import("../taskjuggler/model/Property.zig");
const place = @import("../taskjuggler/edit/place.zig");
const Server = @import("Server.zig");
const plan_file = @import("plan_file.zig");
const protocol = @import("protocol.zig");

const Allocator = std.mem.Allocator;
const eql = std.mem.eql;

// LSP completion kinds
const kind_function = 3;
const kind_class = 7;
const kind_property = 10;
const kind_keyword = 14;
const kind_struct = 22;

/// What can be written at the cursor; false when the request is about no TaskJuggler file
pub fn completion(s: *Server, a: Allocator, id: json.Value, params: json.Value) Server.Error!bool {
    const p = Server.parse(protocol.PositionParams, a, params) orelse return false;
    if (!plan_file.isTaskJuggler(p.textDocument.uri)) return false;
    var o = try plan_file.open(s, a, params, p.textDocument.uri) orelse {
        try s.respond(a, id, null);
        return true;
    };
    defer o.close();
    const text = o.text;
    const at = place.offsetOf(text, .{ .file = o.file, .line = @intCast(p.position.line + 1), .column = @intCast(p.position.character + 1) });
    var start = at;
    while (start > 0 and isIdChar(text[start - 1])) start -= 1;
    var list: List = .{ .a = a, .range = .{ .start = plan_file.positionOf(text, start), .end = p.position } };
    const plan = o.plan.plan;
    const context = contextAt(text, start);
    const before = try wordsBefore(a, text, start);
    if (std.mem.endsWith(u8, text[0..start], "${") or std.mem.endsWith(u8, text[0..start], "$?{")) {
        var it = o.plan.macros.table.iterator();
        while (it.next()) |e| try list.add(e.key_ptr.*, kind_function, null);
    } else if (before.len == 0 or (before.len == 1 and start > 0 and text[start - 1] == ':')) {
        // a keyword, after a scenario's `plan:` too
        for (Context.attrs(context)) |attr| try list.add(attr.keyword.word, kind_keyword, null);
        const extended: []const Context.Attr = switch (context) {
            .task => plan.extensions[0],
            .resource => plan.extensions[1],
            else => &.{},
        };
        for (extended) |attr| try list.add(attr.keyword.word, kind_property, "extend");
    } else if (valueKind(before, context)) |kind| {
        for (plan.properties.items) |prop| if (prop.kind == kind) try list.add(prop.full_id, kindOf(kind), if (prop.name.len > 0) prop.name else null);
    }
    try s.respond(a, id, list.items.items);
    return true;
}

/// The completions of one request, each once, each replacing the word being written
const List = struct {
    a: Allocator,
    range: protocol.Range,
    items: std.ArrayList(protocol.CompletionItem) = .empty,
    seen: std.StringHashMapUnmanaged(void) = .empty,

    fn add(self: *List, label: []const u8, kind: u8, detail: ?[]const u8) Allocator.Error!void {
        const got = try self.seen.getOrPut(self.a, label);
        if (got.found_existing) return;
        try self.items.append(self.a, .{ .label = label, .kind = kind, .detail = detail, .textEdit = .{ .range = self.range, .newText = label } });
    }
};

fn isIdChar(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_' or c == '.' or c == '!';
}

fn kindOf(kind: Property.Kind) u8 {
    return switch (kind) {
        .task, .report, .project => kind_struct,
        .resource => kind_class,
        .account, .shift => kind_property,
    };
}

/// The words of the statement before the byte `start`, on its line, after
/// the last brace
fn wordsBefore(a: Allocator, text: []const u8, start: usize) Allocator.Error![]const []const u8 {
    var from = place.lineStart(text, start);
    if (std.mem.findLastAny(u8, text[from..start], "{}")) |k| from += k + 1;
    var words: std.ArrayList([]const u8) = .empty;
    var it = std.mem.tokenizeAny(u8, text[from..start], " \t,");
    while (it.next()) |w| try words.append(a, w);
    return words.items;
}

/// The kind of property the value being written names, after the words
/// `before` of its statement; null when it names none
fn valueKind(before: []const []const u8, context: Context.Name) ?Property.Kind {
    const first = withoutScenario(before[0]);
    if (eql(u8, first, "supplement")) return if (before.len == 2) kindNamed(before[1]) else null;
    // a booking's first value: in a task a resource, in a resource a task
    if (eql(u8, first, "booking")) return if (before.len > 1) null else if (context == .resource) .task else .resource;
    const table = [_]struct { []const u8, Property.Kind }{
        .{ "depends", .task },         .{ "precedes", .task },         .{ "adopt", .task },
        .{ "taskprefix", .task },      .{ "allocate", .resource },     .{ "alternative", .resource },
        .{ "responsible", .resource }, .{ "managers", .resource },     .{ "resourceprefix", .resource },
        .{ "chargeset", .account },    .{ "accountprefix", .account }, .{ "shift", .shift },
        .{ "shifts", .shift },
    };
    for (table) |t| if (eql(u8, t[0], first)) return t[1];
    return null;
}

fn kindNamed(word: []const u8) ?Property.Kind {
    const table = [_]struct { []const u8, Property.Kind }{ .{ "task", .task }, .{ "resource", .resource }, .{ "account", .account }, .{ "report", .report } };
    for (table) |t| if (eql(u8, t[0], word)) return t[1];
    return null;
}

/// `effort` of `plan:effort`
fn withoutScenario(word: []const u8) []const u8 {
    return if (std.mem.findScalar(u8, word, ':')) |c| word[c + 1 ..] else word;
}

/// The block the byte `at` of `text` is in: the context of the keyword
/// that opens each enclosing brace, from the file's top level
pub fn contextAt(text: []const u8, at: usize) Context.Name {
    var stack: [32]Context.Name = undefined;
    var depth: usize = 0;
    var current: Context.Name = .properties;
    // where the statement on this line, after the last brace, starts
    var from: usize = 0;
    var i: usize = 0;
    while (i < at) : (i += 1) {
        switch (text[i]) {
            '\n' => from = i + 1,
            '"', '\'' => i = stringEnd(text, i),
            '#' => i = lineEnd(text, i),
            '/' => if (i + 1 < text.len and text[i + 1] == '/') {
                i = lineEnd(text, i);
            } else if (i + 1 < text.len and text[i + 1] == '*') {
                i = if (std.mem.findPos(u8, text, i + 2, "*/")) |k| k + 1 else text.len;
            },
            '-' => if (std.mem.startsWith(u8, text[i..], "-8<-")) {
                i = if (std.mem.findPos(u8, text, i + 4, "->8-")) |k| k + 3 else text.len;
            },
            '[' => i = bracketEnd(text, i),
            '{' => {
                if (depth < stack.len) stack[depth] = current;
                depth += 1;
                current = blockAfter(current, text[from..i]);
                from = i + 1;
            },
            '}' => {
                if (depth > 0) {
                    depth -= 1;
                    if (depth < stack.len) current = stack[depth];
                }
                from = i + 1;
            },
            else => {},
        }
    }
    return current;
}

/// The byte of a string's closing quote, a backslash escaping the next
fn stringEnd(text: []const u8, open: usize) usize {
    var i = open + 1;
    while (i < text.len) : (i += 1) {
        if (text[i] == '\\') {
            i += 1;
        } else if (text[i] == text[open]) return i;
    }
    return text.len;
}

/// The byte before the line feed that ends the line holding `i`
fn lineEnd(text: []const u8, i: usize) usize {
    const nl = std.mem.findScalarPos(u8, text, i, '\n') orelse return text.len;
    return nl - 1;
}

/// The byte of the `]` that closes a macro's body
fn bracketEnd(text: []const u8, open: usize) usize {
    var depth: usize = 0;
    var i = open;
    while (i < text.len) : (i += 1) {
        if (text[i] == '[') depth += 1;
        if (text[i] == ']') {
            depth -= 1;
            if (depth == 0) return i;
        }
    }
    return text.len;
}

/// The context of the block a statement opens, in the block `current`
fn blockAfter(current: Context.Name, statement: []const u8) Context.Name {
    var it = std.mem.tokenizeAny(u8, statement, " \t\r");
    const word = withoutScenario(it.next() orelse return current);
    if (eql(u8, word, "supplement")) {
        const kind = kindNamed(it.next() orelse return current) orelse return current;
        return switch (kind) {
            .task => .task,
            .resource => .resource,
            .account => .account,
            .report => .report,
            .shift, .project => current,
        };
    }
    const attr = Context.find(current, word) orelse return current;
    return blockOf(attr.keyword.parts) orelse current;
}

/// The context of the first block among a keyword's parts
fn blockOf(parts: []const Part) ?Context.Name {
    for (parts) |part| switch (part) {
        .block => |b| return b.context,
        .optional, .list, .set => |inner| if (blockOf(inner)) |c| return c,
        .choice => |choices| for (choices) |c| if (blockOf(c)) |found| return found,
        else => {},
    };
    return null;
}

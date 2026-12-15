//! The TaskJuggler file a request is about (#480), read as part of the plan
//! (`[schedule] file`) when the plan includes it, else by itself, with
//! what the editor shows of every open file in place of what is saved.

const std = @import("std");
const json = std.json;

const Files = @import("../taskjuggler/Files.zig");
const Project = @import("../Project.zig");
const Source = @import("../taskjuggler/Source.zig");
const Token = @import("../taskjuggler/Token.zig");
const Workspace = @import("../commands/Workspace.zig");
const Server = @import("Server.zig");
const protocol = @import("protocol.zig");

const Allocator = std.mem.Allocator;

pub const Opened = struct {
    ws: Workspace,
    /// its path from the project's root
    file: []const u8,
    /// its text, as the editor shows it
    text: []const u8,
    plan: Files.Opened,

    pub fn close(self: *Opened) void {
        self.ws.close();
    }

    /// The text of `file`, one of the plan's, as read
    pub fn textOf(self: *const Opened, file: []const u8) ?[]const u8 {
        return self.plan.texts.get(file);
    }

    /// Where `t` is written, as a location
    pub fn location(self: *Opened, s: *Server, a: Allocator, t: Token) Allocator.Error!protocol.Location {
        return .{ .uri = try s.uriOf(a, &self.ws, t.at.file), .range = rangeOf(t) };
    }
};

/// Whether `file` is one of TaskJuggler's
pub fn isTaskJuggler(file: []const u8) bool {
    return std.mem.endsWith(u8, file, ".tjp") or std.mem.endsWith(u8, file, ".tji");
}

/// The TaskJuggler file `uri` names, with its plan; null when it is no such
/// file of a project, or cannot be read
pub fn open(s: *Server, a: Allocator, params: json.Value, uri: []const u8) Server.Error!?Opened {
    var ws = s.open(a, params) orelse return null;
    const got = read(s, a, &ws, uri) catch |e| {
        ws.close();
        return e;
    } orelse {
        ws.close();
        return null;
    };
    return .{ .ws = ws, .file = got.file, .text = got.text, .plan = got.plan };
}

const Read = struct { file: []const u8, text: []const u8, plan: Files.Opened };

fn read(s: *Server, a: Allocator, ws: *Workspace, uri: []const u8) Server.Error!?Read {
    const file = try s.fileOf(a, ws, uri) orelse return null;
    if (!isTaskJuggler(file)) return null;
    var unsaved: std.ArrayList(Project.Unsaved) = .empty;
    var docs = s.docs.iterator();
    while (docs.next()) |d| if (try s.fileOf(a, ws, d.key_ptr.*)) |f| try unsaved.append(a, .{ .file = f, .text = d.value_ptr.* });
    ws.project.unsaved = unsaved.items;
    var files: Files = .{ .io = s.io, .root = ws.root, .project = &ws.project };
    var opened = if (ws.project.schedule_file) |plan| try files.open(a, plan) else null;
    if (if (opened) |had| !had.texts.contains(file) else true) opened = try files.open(a, file);
    const o = opened orelse return null;
    return .{ .file = file, .text = o.texts.get(file) orelse return null, .plan = o };
}

/// The line and character of the byte `at` of `text`, characters counted
/// as the plan's columns are
pub fn positionOf(text: []const u8, at: usize) protocol.Position {
    var line: usize = 0;
    var character: usize = 0;
    for (text[0..@min(at, text.len)]) |c| {
        if (c == '\n') {
            line += 1;
            character = 0;
        } else if (c != '\r' and c & 0xC0 != 0x80) character += 1;
    }
    return .{ .line = line, .character = character };
}

/// The editor's position of a place the scanner gives
pub fn fromSource(p: Source.Position) protocol.Position {
    return .{ .line = p.line -| 1, .character = p.column -| 1 };
}

/// The range of the token `t`, on its line
pub fn rangeOf(t: Token) protocol.Range {
    const start = fromSource(t.at);
    return .{ .start = start, .end = .{ .line = start.line, .character = start.character + characters(t.text) } };
}

/// Whether the cursor at `p` in `file` is on the token `t`, or just after it
pub fn covers(t: Token, file: []const u8, p: protocol.Position) bool {
    if (t.call != null or !std.mem.eql(u8, t.at.file, file)) return false;
    const r = rangeOf(t);
    return p.line == r.start.line and p.character >= r.start.character and p.character <= r.end.character;
}

fn characters(text: []const u8) usize {
    var n: usize = 0;
    for (text) |c| {
        if (c & 0xC0 != 0x80) n += 1;
    }
    return n;
}

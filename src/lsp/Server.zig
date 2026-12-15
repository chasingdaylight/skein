//! The language server: its state and the messages it answers.
//!
//! - `initialize`, `initialized`, `shutdown`, `exit`
//! - the documents the editor has open (full text sync)
//! - diagnostics: the problems of `skein check`, published for every file
//!   when the server starts and whenever a file is opened or saved. The
//!   project is read from the files on disk, so a change shows when it is
//!   saved.
//! - `textDocument/definition`, `references` and `hover` on the ID of an
//!   item, wherever it is written (items.zig); completion
//!   (item_complete.zig) and rename (item_rename.zig)
//! - code lenses above items (lens.zig) and quick fixes (fixes.zig)
//! - the outline of a TaskJuggler file (symbols.zig), and definition,
//!   references and hover in it (navigate.zig), completion
//!   (plan_complete.zig) and rename (plan_rename.zig)
//! - skein's own requests for the editor's views (views.zig) and its
//!   planning views (planning.zig)
//!
//! A request is about the project of the document it names, the nearest
//! `.skein/` above it, or the project it names (`project`, a URI of its
//! root); else the first project found in the editor's folders
//! (projects.zig). Diagnostics are published for every project found.
//! `skein/projects` lists them. The project is read again for each
//! message; nothing is kept between messages but the text of the open
//! documents and the roots of the projects.

// implements: DES-011
const std = @import("std");
const sysinfo = @import("builtin");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const json = std.json;

const Graph = @import("../graph/Graph.zig");
const Item = @import("../graph/Item.zig");
const Report = @import("../Report.zig");
const Workspace = @import("../commands/Workspace.zig");
const check = @import("../commands/check.zig");
const complete = @import("complete.zig");
const fixes = @import("fixes.zig");
const form = @import("form.zig");
const item_complete = @import("item_complete.zig");
const item_rename = @import("item_rename.zig");
const items = @import("items.zig");
const lens = @import("lens.zig");
const network = @import("network.zig");
const planning = @import("planning.zig");
const discovery = @import("projects.zig");
const views = @import("views.zig");
const jsonrpc = @import("jsonrpc.zig");
const protocol = @import("protocol.zig");
const query = @import("query.zig");
const sources = @import("../sources.zig");
const standard_uri = @import("standard_uri.zig");
const standards = @import("standards.zig");
const symbols = @import("symbols.zig");
const uri_paths = @import("uri.zig");

const Server = @This();

pub const Error = Io.Writer.Error || Allocator.Error;

gpa: Allocator,
io: Io,
out: *Io.Writer,
version: []const u8,
style: uri_paths.Style = if (sysinfo.target.os.tag == .windows) .windows else .posix,
/// the roots of the projects found in the editor's folders and of the
/// documents opened since, owned by `gpa`; the first is the one a request
/// that names none is about
projects: std.ArrayList([]u8) = .empty,
/// the directories the editor has open, owned by `gpa`
folders: std.ArrayList([]u8) = .empty,
/// the text of the open documents by URI (keys and values owned by `gpa`)
docs: std.StringHashMapUnmanaged([]u8) = .empty,
/// the URIs of the files with diagnostics published, which a later check
/// clears (keys owned by `gpa`)
published: std.StringHashMapUnmanaged(void) = .empty,
state: enum { uninitialized, running, shut_down } = .uninitialized,
/// false once `exit` has come
running: bool = true,

pub fn deinit(s: *Server) void {
    var docs = s.docs.iterator();
    while (docs.next()) |e| {
        s.gpa.free(e.key_ptr.*);
        s.gpa.free(e.value_ptr.*);
    }
    s.docs.deinit(s.gpa);
    var published = s.published.keyIterator();
    while (published.next()) |k| s.gpa.free(k.*);
    s.published.deinit(s.gpa);
    for (s.projects.items) |r| s.gpa.free(r);
    s.projects.deinit(s.gpa);
    for (s.folders.items) |f| s.gpa.free(f);
    s.folders.deinit(s.gpa);
}

/// The exit code once the client has gone: 0 after `shutdown`
pub fn exitCode(s: *const Server) u8 {
    return if (s.state == .shut_down) 0 else 1;
}

/// Answers one message; `a` is freed after it
pub fn handle(s: *Server, a: Allocator, body: []const u8) Error!void {
    const msg = json.parseFromSliceLeaky(json.Value, a, body, .{}) catch {
        return s.respondError(a, .null, protocol.error_codes.parse_error, "parse error");
    };
    if (msg != .object) return s.respondError(a, .null, protocol.error_codes.invalid_request, "not an object");
    const id = msg.object.get("id");
    // a response to a request of the server's: nothing waits for it
    const method = switch (msg.object.get("method") orelse return) {
        .string => |m| m,
        else => return s.respondError(a, id orelse .null, protocol.error_codes.invalid_request, "no method"),
    };
    const params = msg.object.get("params") orelse .null;
    if (id) |i| return s.request(a, i, method, params);
    return s.notification(a, method, params);
}

fn request(s: *Server, a: Allocator, id: json.Value, method: []const u8, params: json.Value) Error!void {
    if (std.mem.eql(u8, method, "initialize")) return s.initialize(a, id, params);
    if (s.state == .uninitialized) return s.respondError(a, id, protocol.error_codes.server_not_initialized, "not initialized");
    if (std.mem.eql(u8, method, "shutdown")) {
        s.state = .shut_down;
        return s.respond(a, id, null);
    }
    if (std.mem.eql(u8, method, "textDocument/definition")) return items.definition(s, a, id, params);
    if (std.mem.eql(u8, method, "textDocument/references")) return items.references(s, a, id, params);
    if (std.mem.eql(u8, method, "textDocument/hover")) return items.hover(s, a, id, params);
    if (std.mem.eql(u8, method, "textDocument/completion")) return item_complete.completion(s, a, id, params);
    if (std.mem.eql(u8, method, "textDocument/prepareRename")) return item_rename.prepareRename(s, a, id, params);
    if (std.mem.eql(u8, method, "textDocument/rename")) return item_rename.rename(s, a, id, params);
    if (std.mem.eql(u8, method, "textDocument/codeLens")) return lens.codeLens(s, a, id, params);
    if (std.mem.eql(u8, method, "textDocument/codeAction")) return fixes.codeAction(s, a, id, params);
    if (std.mem.eql(u8, method, "textDocument/documentSymbol")) return symbols.documentSymbol(s, a, id, params);
    if (std.mem.eql(u8, method, "skein/projects")) return s.listProjects(a, id);
    if (std.mem.eql(u8, method, "skein/standardText")) return standards.text(s, a, id, params);
    if (std.mem.eql(u8, method, "skein/items")) return views.items(s, a, id, params);
    if (std.mem.eql(u8, method, "skein/itemAt")) return views.itemAt(s, a, id, params);
    if (std.mem.eql(u8, method, "skein/trace")) return views.trace(s, a, id, params);
    if (std.mem.eql(u8, method, "skein/coverage")) return views.coverage(s, a, id, params);
    if (std.mem.eql(u8, method, "skein/render")) return views.render(s, a, id, params);
    if (std.mem.eql(u8, method, "skein/graph")) return network.graph(s, a, id, params);
    if (std.mem.eql(u8, method, "skein/form")) return form.form(s, a, id, params);
    if (std.mem.eql(u8, method, "skein/saveItem")) return form.save(s, a, id, params);
    if (std.mem.eql(u8, method, "skein/schedule")) return planning.scheduleOf(s, a, id, params);
    if (std.mem.eql(u8, method, "skein/plan")) return planning.plan(s, a, id, params);
    return s.respondError(a, id, protocol.error_codes.method_not_found, method);
}

fn notification(s: *Server, a: Allocator, method: []const u8, params: json.Value) Error!void {
    if (std.mem.eql(u8, method, "exit")) {
        s.running = false;
        return;
    }
    if (s.state != .running) return;
    if (std.mem.eql(u8, method, "initialized")) return s.publish(a);
    if (std.mem.eql(u8, method, "textDocument/didOpen")) {
        const p = parse(protocol.DidOpenParams, a, params) orelse return;
        try s.setText(p.textDocument.uri, p.textDocument.text);
        try s.adopt(a, p.textDocument.uri);
        return s.publish(a);
    }
    if (std.mem.eql(u8, method, "textDocument/didChange")) {
        const p = parse(protocol.DidChangeParams, a, params) orelse return;
        if (p.contentChanges.len > 0) try s.setText(p.textDocument.uri, p.contentChanges[p.contentChanges.len - 1].text);
        return;
    }
    if (std.mem.eql(u8, method, "textDocument/didSave")) return s.publish(a);
    if (std.mem.eql(u8, method, "workspace/didChangeWatchedFiles")) return s.publish(a);
    if (std.mem.eql(u8, method, "workspace/didChangeWorkspaceFolders")) {
        const event = field(params, "event");
        for (try s.folderPaths(a, field(event, "removed"))) |gone| {
            var i: usize = 0;
            while (i < s.folders.items.len) {
                if (uri_paths.samePath(s.style, s.folders.items[i], gone)) s.gpa.free(s.folders.orderedRemove(i)) else i += 1;
            }
        }
        try s.addFolders(try s.folderPaths(a, field(event, "added")));
        try s.findProjects(a);
        return s.publish(a);
    }
    if (std.mem.eql(u8, method, "textDocument/didClose")) {
        const p = parse(protocol.TextDocumentParams, a, params) orelse return;
        if (s.docs.fetchRemove(p.textDocument.uri)) |kv| {
            s.gpa.free(kv.key);
            s.gpa.free(kv.value);
        }
    }
}

fn initialize(s: *Server, a: Allocator, id: json.Value, params: json.Value) Error!void {
    if (s.state != .uninitialized) return s.respondError(a, id, protocol.error_codes.invalid_request, "initialized already");
    try s.addFolders(try s.foldersOf(a, params));
    try s.findProjects(a);
    s.state = .running;
    try s.respond(a, id, protocol.InitializeResult{ .serverInfo = .{ .name = "skein", .version = s.version } });
}

/// The directories the editor has open: every one of `workspaceFolders`,
/// else `rootUri`, else `rootPath`
fn foldersOf(s: *Server, a: Allocator, params: json.Value) Allocator.Error![]const []const u8 {
    const folders = try s.folderPaths(a, field(params, "workspaceFolders"));
    if (folders.len > 0) return folders;
    if (field(params, "rootUri") == .string) {
        if (try uri_paths.toPath(a, field(params, "rootUri").string, s.style)) |path| return a.dupe([]const u8, &.{path});
    }
    if (field(params, "rootPath") == .string) return a.dupe([]const u8, &.{field(params, "rootPath").string});
    return &.{};
}

/// The paths of a list of workspace folders (`{ "uri": URI }`)
fn folderPaths(s: *Server, a: Allocator, list: json.Value) Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    if (list != .array) return out.items;
    for (list.array.items) |f| {
        const u = field(f, "uri");
        if (u != .string) continue;
        if (try uri_paths.toPath(a, u.string, s.style)) |path| try out.append(a, path);
    }
    return out.items;
}

fn addFolders(s: *Server, paths: []const []const u8) Allocator.Error!void {
    for (paths) |path| {
        const copy = try s.gpa.dupe(u8, path);
        errdefer s.gpa.free(copy);
        try s.folders.append(s.gpa, copy);
    }
}

/// The projects again: those of the folders, then those of the open
/// documents
fn findProjects(s: *Server, a: Allocator) Allocator.Error!void {
    for (s.projects.items) |r| s.gpa.free(r);
    s.projects.clearRetainingCapacity();
    const folders: []const []const u8 = @ptrCast(s.folders.items);
    try discovery.discover(s.gpa, s.io, folders, &s.projects);
    var docs = s.docs.keyIterator();
    while (docs.next()) |uri| try s.adopt(a, uri.*);
}

/// Remembers the project of the document `uri`, when it is in one, so
/// that its problems are published
fn adopt(s: *Server, a: Allocator, uri: []const u8) Allocator.Error!void {
    const path = try uri_paths.toPath(a, try standard_uri.asFile(a, uri), s.style) orelse return;
    const root = discovery.rootOf(a, s.io, path) orelse return;
    try discovery.add(s.gpa, &s.projects, root);
}

/// `skein/projects`: the name and root of each project
fn listProjects(s: *Server, a: Allocator, id: json.Value) Error!void {
    const Entry = struct { name: []const u8, uri: []const u8 };
    var out: std.ArrayList(Entry) = .empty;
    for (s.projects.items) |root| {
        var ws = s.openAt(a, root) orelse continue;
        defer ws.close();
        try out.append(a, .{ .name = ws.project.name, .uri = try uri_paths.fromPath(a, ws.root_path, s.style) });
    }
    try s.respond(a, id, out.items);
}

fn setText(s: *Server, uri: []const u8, text: []const u8) Allocator.Error!void {
    const copy = try s.gpa.dupe(u8, text);
    errdefer s.gpa.free(copy);
    if (s.docs.getPtr(uri)) |old| {
        s.gpa.free(old.*);
        old.* = copy;
        return;
    }
    const key = try s.gpa.dupe(u8, uri);
    errdefer s.gpa.free(key);
    try s.docs.put(s.gpa, key, copy);
}

/// The project a request is about, read from its files: the one `params`
/// names (`project`, a URI of its root or of a place in it), else that of
/// the document it names (`textDocument.uri` or `uri`), else the first
/// project found; null when there is none
pub fn open(s: *Server, a: Allocator, params: json.Value) ?Workspace {
    const start = (s.startOf(a, params) catch return null) orelse return null;
    return s.openAt(a, start);
}

fn startOf(s: *Server, a: Allocator, params: json.Value) Allocator.Error!?[]const u8 {
    const named = field(params, "project");
    if (named == .string) return uri_paths.toPath(a, named.string, s.style);
    const doc = field(field(params, "textDocument"), "uri");
    const u = if (doc == .string) doc else field(params, "uri");
    if (u == .string) {
        const path = try uri_paths.toPath(a, try standard_uri.asFile(a, u.string), s.style) orelse return null;
        if (!standard_uri.isStandard(u.string)) return path;
        // a standard's place is not on disk: its project is the one above it
        var at: []const u8 = path;
        while (Io.Dir.path.dirname(at)) |parent| : (at = parent) {
            if (discovery.rootOf(a, s.io, parent)) |root| return root;
        }
        return path;
    }
    if (s.projects.items.len > 0) return s.projects.items[0];
    return null;
}

/// The project at `start` or above it
fn openAt(s: *Server, a: Allocator, start: []const u8) ?Workspace {
    const opened = Workspace.open(a, s.io, .{ .root = start }) catch return null;
    return switch (opened) {
        .ok => |ws| ws,
        .failed => null,
    };
}

/// The URI of a file of the project; a standard skein provides has its own
/// scheme, as it is not on disk (standard_uri.zig)
pub fn uriOf(s: *Server, a: Allocator, ws: *const Workspace, file: []const u8) Allocator.Error![]const u8 {
    const path = try Io.Dir.path.join(a, &.{ ws.root_path, file });
    const uri = try uri_paths.fromPath(a, path, s.style);
    return if (sources.provided(&ws.project, file) != null) standard_uri.asStandard(a, uri) else uri;
}

/// The path from the project's root, with forward slashes, of the file
/// `uri` names; null when it is not a file of the project
pub fn fileOf(s: *Server, a: Allocator, ws: *const Workspace, uri: []const u8) Allocator.Error!?[]const u8 {
    const path = try uri_paths.toPath(a, try standard_uri.asFile(a, uri), s.style) orelse return null;
    const root = ws.root_path;
    if (path.len <= root.len + 1 or !uri_paths.samePath(s.style, path[0..root.len], root)) return null;
    if (path[root.len] != '/' and path[root.len] != '\\') return null;
    const file = try a.dupe(u8, path[root.len + 1 ..]);
    std.mem.replaceScalar(u8, file, '\\', '/');
    return file;
}

/// What the editor shows of `uri` (the file `file` of the project), which
/// may not be saved yet; null when it cannot be read
pub fn textOf(s: *Server, a: Allocator, ws: *const Workspace, uri: []const u8, file: []const u8) ?[]const u8 {
    // zwanzig-disable-next-line swallowed-error -- a file that cannot be read has no text
    return s.docs.get(uri) orelse sources.read(a, s.io, ws.root, &ws.project, file, .limited(1 << 26)) catch null;
}

/// Publishes the problems again, after a change the server made
pub fn publishAll(s: *Server, a: Allocator) Error!void {
    return s.publish(a);
}

/// Checks every project and publishes its problems, file by file; a file
/// that had problems and has none now is told so
fn publish(s: *Server, a: Allocator) Error!void {
    var by_file: std.array_hash_map.String(std.ArrayList(protocol.Diagnostic)) = .empty;
    for (s.projects.items) |root| {
        var ws = s.openAt(a, root) orelse continue;
        defer ws.close();
        try check.all(a, s.io, &ws);
        // LSP severities: 1 an error, 2 a warning
        for ([_]struct { list: []const Report.Problem, severity: u8 }{
            .{ .list = ws.report.problems.items, .severity = 1 },
            .{ .list = ws.report.warnings.items, .severity = 2 },
        }) |kind| for (kind.list) |p| {
            const entry = try by_file.getOrPut(a, try s.uriOf(a, &ws, p.file));
            if (!entry.found_existing) entry.value_ptr.* = .empty;
            const line: usize = if (p.line > 0) p.line - 1 else 0;
            const column: usize = if (p.column > 0) p.column - 1 else 0;
            try entry.value_ptr.append(a, .{
                // to the end of the line: an editor ends the range where the line does
                .range = .{ .start = .{ .line = line, .character = column }, .end = .{ .line = line, .character = 10_000 } },
                .severity = kind.severity,
                .message = p.message,
                .data = if (p.fix) |f| .{ .old = f.old, .new = f.new } else null,
            });
        };
    }
    // the files that had problems and have none now
    var old = s.published.keyIterator();
    while (old.next()) |uri| {
        if (by_file.contains(uri.*)) continue;
        try s.notify(a, "textDocument/publishDiagnostics", protocol.PublishDiagnosticsParams{ .uri = uri.*, .diagnostics = &.{} });
    }
    for (by_file.keys(), by_file.values()) |uri, list| {
        try s.notify(a, "textDocument/publishDiagnostics", protocol.PublishDiagnosticsParams{ .uri = uri, .diagnostics = list.items });
    }
    // remember which files have problems now
    var keys = s.published.keyIterator();
    while (keys.next()) |k| s.gpa.free(k.*);
    s.published.clearRetainingCapacity();
    for (by_file.keys()) |file| {
        const key = try s.gpa.dupe(u8, file);
        errdefer s.gpa.free(key);
        try s.published.put(s.gpa, key, {});
    }
}

/// The item the cursor is on, with the project it is in
pub const Found = struct { ws: Workspace, item: *const Item };

pub fn find(s: *Server, a: Allocator, params: json.Value) Allocator.Error!?Found {
    const p = parse(protocol.PositionParams, a, params) orelse return null;
    var ws = s.open(a, params) orelse return null;
    if (!ws.items_read) {
        ws.close();
        return null;
    }
    const file = try s.fileOf(a, &ws, p.textDocument.uri) orelse {
        ws.close();
        return null;
    };
    // what the editor shows, which may not be saved yet
    const text = s.docs.get(p.textDocument.uri) orelse sources.read(a, s.io, ws.root, &ws.project, file, .limited(1 << 26)) catch {
        ws.close();
        return null;
    };
    const item = query.itemAt(&ws.graph, file, text, .{ .line = p.position.line, .character = p.position.character }) orelse {
        ws.close();
        return null;
    };
    return .{ .ws = ws, .item = item };
}

fn notify(s: *Server, a: Allocator, method: []const u8, params: anytype) Error!void {
    const body = try a.print("{{\"jsonrpc\":\"2.0\",\"method\":{f},\"params\":{f}}}", .{ fmtJson(method), fmtJson(params) });
    try jsonrpc.writeMessage(s.out, body);
}

pub fn respond(s: *Server, a: Allocator, id: json.Value, result: anytype) Error!void {
    const body = try a.print("{{\"jsonrpc\":\"2.0\",\"id\":{f},\"result\":{f}}}", .{ fmtJson(id), fmtJson(result) });
    try jsonrpc.writeMessage(s.out, body);
}

pub fn respondError(s: *Server, a: Allocator, id: json.Value, code: i64, message: []const u8) Error!void {
    const e: protocol.ResponseError = .{ .code = code, .message = message };
    const body = try a.print("{{\"jsonrpc\":\"2.0\",\"id\":{f},\"error\":{f}}}", .{ fmtJson(id), fmtJson(e) });
    try jsonrpc.writeMessage(s.out, body);
}

/// The member `name` of `v`, null when there is none
pub fn field(v: json.Value, name: []const u8) json.Value {
    if (v != .object) return .null;
    return v.object.get(name) orelse .null;
}

fn fmtJson(v: anytype) json.Formatter(@TypeOf(v)) {
    return json.fmt(v, .{ .emit_null_optional_fields = false });
}

/// `params` as a `T`, or null when they do not fit
pub fn parse(comptime T: type, a: Allocator, params: json.Value) ?T {
    // zwanzig-disable-next-line swallowed-error -- parameters of another shape are none
    return json.parseFromValueLeaky(T, a, params, .{ .ignore_unknown_fields = true }) catch null;
}

test {
    _ = jsonrpc;
    _ = query;
    _ = uri_paths;
    _ = complete;
    _ = discovery;
    _ = Graph;
    _ = @import("_test/server.zig");
    _ = @import("_test/views.zig");
    _ = @import("_test/planning.zig");
    _ = @import("_test/symbols.zig");
    _ = @import("_test/navigate.zig");
    _ = @import("_test/plan_edit.zig");
    _ = @import("_test/plan_items.zig");
    _ = @import("_test/plan_diagnostics.zig");
    _ = @import("_test/form.zig");
    _ = standard_uri;
    _ = @import("_test/standards.zig");
}

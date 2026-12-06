//! GitLab's requirements kept to the items through its GraphQL API, against
//! answers recorded in the shapes GitLab gives them, where a requirement's
//! IID (`REQ-N`) and its work item's IID differ (#402): one created, one
//! brought back to its item, one archived, an old entry rewritten, one
//! naming an issue refused, and the map kept.

// req: forge.gitlab-requirements-api
const std = @import("std");
const testing = std.testing;

const Forge = @import("../Forge.zig");
const github = @import("../github.zig");
const publish_command = @import("../../commands/gitlab_publish.zig");
const publish = @import("../gitlab_publish.zig");

fn write(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(testing.io, parent);
    try dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
}

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

/// The requests GitLab was sent, joined
var sent: std.ArrayList(u8) = .empty;

/// A work item as GitLab gives one
inline fn item(comptime iid: []const u8, comptime title: []const u8, comptime type_name: []const u8, comptime widgets: []const u8) []const u8 {
    return "{\"id\":\"gid://gitlab/WorkItem/9" ++ iid ++ "\",\"iid\":\"" ++ iid ++ "\",\"title\":\"" ++ title ++ "\",\"state\":\"OPEN\",\"workItemType\":{\"name\":\"" ++ type_name ++ "\"},\"widgets\":[" ++ widgets ++ "]}";
}

/// The answer to the lookup of the map's `n`: REQ-n's work item IID, and
/// the work item whose IID is n
inline fn lookup(comptime req: []const u8, comptime by_number: []const u8) []const u8 {
    return "{\"data\":{\"project\":{\"requirement\":" ++ req ++ "},\"namespace\":{\"workItem\":" ++ by_number ++ "}}}";
}

inline fn one(comptime w: []const u8) []const u8 {
    return "{\"data\":{\"namespace\":{\"workItem\":" ++ w ++ "}}}";
}

const answers = [_]struct { []const u8, []const u8 }{
    // REQ-1 is work item 11; work item 1 is an issue
    .{ "\"i\":\"1\"}", lookup("{\"workItemIid\":\"11\"}", item("1", "A bug", "Issue", "")) },
    .{ "\"i\":\"11\"}", one(item("11", "r.a: An old title.", "Requirement", "{\"description\":\"An old text.\"},{\"legacyIid\":1}")) },
    // REQ-2 is work item 2
    .{ "\"i\":\"2\"}", lookup("{\"workItemIid\":\"2\"}", item("2", "r.same: As it is.", "Requirement", "{\"description\":\"As it is.\\n\"},{\"legacyIid\":2}")) },
    // REQ-3 is work item 13
    .{ "\"i\":\"3\"}", lookup("{\"workItemIid\":\"13\"}", item("3", "A task", "Task", "")) },
    .{ "\"i\":\"13\"}", one(item("13", "r.gone: Gone.", "Requirement", "{\"legacyIid\":3}")) },
    // an old entry: 5 is the work item IID of r.old, REQ-4; REQ-5 is another's
    .{ "\"i\":\"5\"}", lookup("{\"workItemIid\":\"15\"}", item("5", "r.old: Old.", "Requirement", "{\"description\":\"Old.\"},{\"legacyIid\":4}")) },
    .{ "\"i\":\"15\"}", one(item("15", "r.other: Another.", "Requirement", "{\"legacyIid\":5}")) },
    // 6 is no requirement, and work item 6 an issue with the item's ID
    .{ "\"i\":\"6\"}", lookup("null", item("6", "r.issue: Not one.", "Issue", "")) },
};

fn fake(io: std.Io, arena: std.mem.Allocator, forge: *const Forge, body: []const u8, body_path: []const u8) anyerror!github.Reply {
    _ = io;
    _ = arena;
    _ = forge;
    _ = body_path;
    try sent.appendSlice(testing.allocator, body);
    try sent.append(testing.allocator, '\n');
    if (std.mem.find(u8, body, "workItemTypes") != null) return .{ .body = "{\"data\":{\"namespace\":{\"workItemTypes\":{\"nodes\":[{\"id\":\"gid://gitlab/WorkItems::Type/1\",\"name\":\"Issue\"},{\"id\":\"gid://gitlab/WorkItems::Type/9\",\"name\":\"Requirement\"}]}}}}" };
    if (std.mem.find(u8, body, "workItemCreate") != null) return .{ .body = "{\"data\":{\"workItemCreate\":{\"workItem\":" ++ item("20", "r.new: Not yet in GitLab.", "Requirement", "{\"legacyIid\":7}") ++ ",\"errors\":[]}}}" };
    if (std.mem.find(u8, body, "workItemUpdate") != null) return .{ .body = "{\"data\":{\"workItemUpdate\":{\"workItem\":{\"iid\":\"11\"},\"errors\":[]}}}" };
    for (answers) |a| if (std.mem.find(u8, body, a[0]) != null) return .{ .body = a[1] };
    return .{ .body = "{\"errors\":[{\"message\":\"unexpected request\"}]}" };
}

test "requirements created, updated and archived through the API, and the map kept" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = tmp.dir;
    try write(dir, ".skein/config.toml", "[[sources]]\npath = \"spec\"\n\n[forge]\nkind = \"gitlab\"\nrepository = \"group/project\"\n");
    try write(dir, ".skein/types/req.toml", "statuses = [\"draft\", \"removed\"]\ntombstone = \"removed\"\n");
    try write(dir, "spec/all.md",
        \\%req[r.a] A new title.
        \\
        \\%req[r.new] Not yet in GitLab.
        \\
        \\%req[r.same] As it is.
        \\
        \\%req[r.gone removed] Gone.
        \\
        \\%req[r.old] Old.
        \\
        \\%req[r.issue] Not one.
        \\
    );
    try write(dir, ".skein/gitlab-requirements.toml", "\"r.a\" = 1\n\"r.same\" = 2\n\"r.gone\" = 3\n\"r.old\" = 5\n\"r.issue\" = 6\n");
    const root = try dir.realPathFileAlloc(testing.io, ".", a);

    publish.call = fake;
    defer publish.call = @import("../gitlab.zig").graphql;
    defer sent.deinit(testing.allocator);

    // a dry run asks, and changes nothing
    const dry = try publish_command.run(testing.io, a, .{ .common = .{ .root = root }, .dry_run = true });
    try testing.expectEqual(.problems, dry.status);
    try testing.expectEqualStrings(
        \\r.a: updated (REQ-1)
        \\r.new: created
        \\r.gone: archived (REQ-3)
        \\r.old: REQ-4, which the map had as its work item IID, 5
        \\r.issue: neither REQ-6 nor work item 6 is a requirement titled with its ID; the entry is left as it is
        \\skein: would be: 1 created, 1 updated, 0 reopened, 1 archived, 2 as they are, 1 refused; 1 entry of the map held a work item IID, to be rewritten as the requirement IID; nothing written
        \\
    , dry.text);
    try testing.expect(std.mem.find(u8, sent.items, "mutation") == null);
    sent.clearRetainingCapacity();

    const done = (try publish_command.run(testing.io, a, .{ .common = .{ .root = root } })).text;
    try expectContains(done, "r.new: created (REQ-7)\n");
    try expectContains(done, "1 created, 1 updated, 0 reopened, 1 archived, 2 as they are, 1 refused; 1 entry of the map held a work item IID, rewritten as the requirement IID; the map is in .skein/gitlab-requirements.toml");
    // the work items written are the requirements', never those the numbers name
    try expectContains(sent.items, "\"in\":{\"id\":\"gid://gitlab/WorkItem/911\",\"title\":\"r.a: A new title.\",\"descriptionWidget\":{\"description\":\"A new title.\"}}");
    try expectContains(sent.items, "\"in\":{\"id\":\"gid://gitlab/WorkItem/913\",\"stateEvent\":\"CLOSE\"}");
    try testing.expect(std.mem.find(u8, sent.items, "WorkItem/91\"") == null);
    try testing.expect(std.mem.find(u8, sent.items, "WorkItem/96\"") == null);
    try expectContains(sent.items, "\"ty\":\"gid://gitlab/WorkItems::Type/9\"");
    const map = try dir.readFileAlloc(testing.io, ".skein/gitlab-requirements.toml", a, .limited(1 << 16));
    try expectContains(map, "\"r.old\" = 4\n");
    try expectContains(map, "\"r.issue\" = 6\n");
    try expectContains(map, "\"r.new\" = 7\n");

    // the forge must be GitLab
    try write(dir, ".skein/config.toml", "[[sources]]\npath = \"spec\"\n");
    try testing.expectEqual(.misuse, (try publish_command.run(testing.io, a, .{ .common = .{ .root = root } })).status);
}

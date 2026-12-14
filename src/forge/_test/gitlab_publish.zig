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
    // REQ-7 is work item 17, of an item that is gone
    .{ "\"i\":\"7\"}", lookup("{\"workItemIid\":\"17\"}", item("7", "A bug", "Issue", "")) },
    .{ "\"i\":\"17\"}", one(item("17", "r.deleted: Deleted.", "Requirement", "{\"legacyIid\":7}")) },
    // REQ-8 is work item 18, of an item outside the profile
    .{ "\"i\":\"8\"}", lookup("{\"workItemIid\":\"18\"}", item("8", "A task", "Task", "")) },
    .{ "\"i\":\"18\"}", one(item("18", "r.plan: Planned.", "Requirement", "{\"description\":\"Planned.\"},{\"legacyIid\":8}")) },
    // REQ-9 is work item 19, titled with the item's former ID
    .{ "\"i\":\"9\"}", lookup("{\"workItemIid\":\"19\"}", item("9", "A task", "Task", "")) },
    .{ "\"i\":\"19\"}", one(item("19", "r.was: Moved.", "Requirement", "{\"description\":\"Moved.\"},{\"legacyIid\":9}")) },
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
    defer {
        sent.deinit(testing.allocator);
        sent = .empty;
    }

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

test "under a profile: removed and gone items archived, others left and said so" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = tmp.dir;
    try write(dir, ".skein/config.toml", "[[sources]]\npath = \"spec\"\n\n[forge]\nkind = \"gitlab\"\nrepository = \"group/project\"\n");
    try write(dir, ".skein/types/req.toml", "statuses = [\"draft\", \"implemented\", \"removed\"]\ntombstone = \"removed\"\n");
    try write(dir, ".skein/profiles/done.toml", "types = [\"req\"]\nstatuses = [\"implemented\"]\n");
    try write(dir, "spec/all.md",
        \\%req[r.same implemented] As it is.
        \\
        \\%req[r.gone removed] Gone.
        \\
        \\%req[r.plan draft] Planned.
        \\
        \\%req[r.moved implemented aliases=r.was] Moved.
        \\
    );
    try write(dir, ".skein/gitlab-requirements.toml", "\"r.same\" = 2\n\"r.gone\" = 3\n\"r.deleted\" = 7\n\"r.plan\" = 8\n\"r.was\" = 9\n");
    const root = try dir.realPathFileAlloc(testing.io, ".", a);

    publish.call = fake;
    defer publish.call = @import("../gitlab.zig").graphql;
    defer {
        sent.deinit(testing.allocator);
        sent = .empty;
    }

    const run = try publish_command.run(testing.io, a, .{ .common = .{ .root = root }, .profile = "done" });
    try testing.expectEqualStrings(
        \\r.gone: archived (REQ-3)
        \\r.plan: REQ-8 left as it is: the item is not in the profile
        \\r.moved: updated (REQ-9)
        \\r.deleted: archived (REQ-7): the item is gone
        \\skein: 0 created, 1 updated, 0 reopened, 2 archived, 1 as they are, 1 left as it is, not in the profile; the map is in .skein/gitlab-requirements.toml
        \\
    , run.text);
    try expectContains(sent.items, "\"in\":{\"id\":\"gid://gitlab/WorkItem/913\",\"stateEvent\":\"CLOSE\"}");
    try expectContains(sent.items, "\"in\":{\"id\":\"gid://gitlab/WorkItem/917\",\"stateEvent\":\"CLOSE\"}");
    try expectContains(sent.items, "\"in\":{\"id\":\"gid://gitlab/WorkItem/919\",\"title\":\"r.moved: Moved.\"");
    // the entry under the former ID is the item's now
    const map = try dir.readFileAlloc(testing.io, ".skein/gitlab-requirements.toml", a, .limited(1 << 16));
    try expectContains(map, "\"r.moved\" = 9\n");
    try testing.expect(std.mem.find(u8, map, "r.was") == null);

    // with --archive-outside, the requirement of the item outside the profile is archived too (#419)
    sent.clearRetainingCapacity();
    const outside = try publish_command.run(testing.io, a, .{ .common = .{ .root = root }, .profile = "done", .archive_outside = true });
    try expectContains(outside.text, "r.plan: archived (REQ-8): the item is not in the profile\n");
    try testing.expect(std.mem.find(u8, outside.text, "left as it is") == null);
    try expectContains(sent.items, "\"in\":{\"id\":\"gid://gitlab/WorkItem/918\",\"stateEvent\":\"CLOSE\"}");
    try expectContains(try dir.readFileAlloc(testing.io, ".skein/gitlab-requirements.toml", a, .limited(1 << 16)), "\"r.plan\" = 8\n");
}

/// What GitLab answers every request in `unseenFake`
var answer: []const u8 = "";

fn unseenFake(io: std.Io, arena: std.mem.Allocator, forge: *const Forge, body: []const u8, body_path: []const u8) anyerror!github.Reply {
    _ = .{ io, arena, forge, body, body_path };
    return .{ .body = answer };
}

test "a project GitLab does not show, one without requirements, and a dry run that asks" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = tmp.dir;
    try write(dir, ".skein/config.toml", "[[sources]]\npath = \"spec\"\n\n[forge]\nkind = \"gitlab\"\nrepository = \"group/project\"\n");
    try write(dir, ".skein/types/req.toml", "");
    try write(dir, "spec/all.md", "%req[r.new] New.\n");
    const root = try dir.realPathFileAlloc(testing.io, ".", a);

    publish.call = unseenFake;
    defer publish.call = @import("../gitlab.zig").graphql;
    const unseen = "skein: GitLab shows no project group/project here: it does not exist, or it is private and needs glab signed in to gitlab.com or a token in GITLAB_TOKEN\n";

    // a dry run of creations asks for the type, and fails as the run would
    answer = "{\"data\":{\"namespace\":null}}";
    const dry = try publish_command.run(testing.io, a, .{ .common = .{ .root = root }, .dry_run = true });
    try testing.expectEqual(.problems, dry.status);
    try testing.expectEqualStrings(unseen, dry.text);

    // a project without the type
    answer = "{\"data\":{\"namespace\":{\"workItemTypes\":{\"nodes\":[{\"id\":\"gid://gitlab/WorkItems::Type/1\",\"name\":\"Issue\"}]}}}}";
    try testing.expectEqualStrings("skein: the project has no work item type 'Requirement' (GitLab Ultimate, with requirements)\n", (try publish_command.run(testing.io, a, .{ .common = .{ .root = root }, .dry_run = true })).text);

    // an entry of the map, looked up in a project GitLab does not show
    try write(dir, ".skein/gitlab-requirements.toml", "\"r.new\" = 1\n");
    answer = "{\"data\":{\"project\":null,\"namespace\":null}}";
    try testing.expectEqualStrings(unseen, (try publish_command.run(testing.io, a, .{ .common = .{ .root = root } })).text);

    // and in one that is there, without such a requirement
    answer = "{\"data\":{\"project\":{\"requirement\":null},\"namespace\":{\"workItem\":null}}}";
    try expectContains((try publish_command.run(testing.io, a, .{ .common = .{ .root = root } })).text, "r.new: neither REQ-1 nor work item 1 is a requirement titled with its ID");
}

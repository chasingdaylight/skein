//! Starting a project from a template, and taking a template's files into
//! the project to change them.

// req: templates.init, templates.eject, templates.documents
const std = @import("std");
const testing = std.testing;

const check_command = @import("../../commands/check.zig");
const coverage_command = @import("../../commands/coverage.zig");
const render_command = @import("../../commands/render.zig");
const init_command = @import("../../commands/init.zig");
const template_command = @import("../../commands/template.zig");
const Template = @import("../Template.zig");

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.find(u8, haystack, needle) == null) {
        std.debug.print("expected to find:\n{s}\nin:\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

fn rootOf(a: std.mem.Allocator, tmp: anytype) ![]const u8 {
    return tmp.dir.realPathFileAlloc(testing.io, ".", a);
}

test "init with a template starts a project that checks clean" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);

    const started = try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"langspec"} });
    try testing.expectEqual(.ok, started.status);
    try expectContains(started.text, "from the template langspec, with 4 documents");
    const config = try tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    try expectContains(config, "template = [\"langspec\"]");
    // the template's own config.toml, after the configuration init writes
    try expectContains(config, "path = \"docs\"\n\n# Conformance tests cite the rules");
    for ([_][]const u8{ "charter", "introduction", "glossary", "coverage" }) |doc| {
        _ = try tmp.dir.readFileAlloc(testing.io, try a.print("docs/swe/{s}.md", .{doc}), a, .limited(1 << 16));
    }

    const checked = try check_command.run(testing.io, a, .{ .root = root });
    try testing.expectEqual(.ok, checked.status);

    const again = try init_command.run(testing.io, a, .{ .root = root });
    try testing.expectEqual(.misuse, again.status);
    try expectContains(again.text, "there is a project here already");
}

test "init without a template, and with one skein does not have" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);

    const unknown = try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"nope"} });
    try testing.expectEqual(.misuse, unknown.status);
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, ".skein", .{}));

    const plain = try init_command.run(testing.io, a, .{ .root = root });
    try testing.expectEqual(.ok, plain.status);
    try expectContains(plain.text, "with 0 documents");
    const config = try tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    try testing.expect(std.mem.find(u8, config, "template") == null);

    // --root is where the project starts, a directory inside another project too
    try tmp.dir.createDirPath(testing.io, "sub");
    const inner = try tmp.dir.realPathFileAlloc(testing.io, "sub", a);
    try testing.expectEqual(.ok, (try init_command.run(testing.io, a, .{ .root = inner })).status);
    try tmp.dir.access(testing.io, "sub/.skein/config.toml", .{});
}

// req: templates.npr
test "a project under NPR 7150.2D: its class chooses the requirements and the traces" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);

    const started = try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"npr7150.2d"} });
    try testing.expectEqual(.ok, started.status);
    // the standard, read-only, where the template's configuration says
    _ = try tmp.dir.readFileAlloc(testing.io, "standards/npr7150.2d/chapter-3.md", a, .limited(1 << 20));
    _ = try tmp.dir.readFileAlloc(testing.io, "standards/npr7150.2d/guidance.md", a, .limited(1 << 20));
    // the class is the project's to give
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "needs the option 'class'");

    const config = try tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    const given = try std.mem.replaceOwned(u8, a, config, "# \"class\" = \"\"", "\"class\" = \"C\"");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = given });
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems");
    const plain = (try coverage_command.run(testing.io, a, .{ .common = .{ .root = root } })).text;
    try expectContains(plain, "complies links to swe items: 0 of 88");
    // class C traces requirements to design; the example procedure verifies the example requirement
    try expectContains(plain, "satisfies links to requirement items: 0 of 1");
    try expectContains(plain, "verifies links to requirement items: 1 of 1");

    const safety = try std.mem.replaceOwned(u8, a, given, "\"safety-critical\" = \"false\"", "\"safety-critical\" = \"true\"");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = safety });
    try expectContains((try coverage_command.run(testing.io, a, .{ .common = .{ .root = root } })).text, "complies links to swe items: 0 of 92");

    // at PDR, the development plan is expected updated; the skeleton is a draft
    const at_pdr = try std.mem.replaceOwned(u8, a, given, "# milestone = \"pdr\"", "milestone = \"pdr\"");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = at_pdr });
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "document SW-SDP is at D; at pdr, PRD-01 is expected to be at U");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = given });

    // the handbook's product maturity and review checklists, read-only
    const maturity = try tmp.dir.readFileAlloc(testing.io, "standards/npr7150.2d/maturity.md", a, .limited(1 << 20));
    try testing.expectEqual(54, std.mem.count(u8, maturity, "\n%product[PRD-"));
    const checklists = try tmp.dir.readFileAlloc(testing.io, "standards/npr7150.2d/review-checklists.md", a, .limited(1 << 20));
    try testing.expectEqual(13, std.mem.count(u8, checklists, "\n%sw-check[SWR-"));

    // class D does not trace to design
    const d = try std.mem.replaceOwned(u8, a, given, "\"class\" = \"C\"", "\"class\" = \"D\"");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = d });
    const class_d = (try coverage_command.run(testing.io, a, .{ .common = .{ .root = root } })).text;
    try testing.expect(std.mem.find(u8, class_d, "satisfies links") == null);
}

// req: templates.nasa-std-8739.8b
test "software assurance under NASA-STD-8739.8B, with the NPR 7150.2D template" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);

    const started = try init_command.run(testing.io, a, .{ .root = root, .templates = &.{ "npr7150.2d", "nasa-std-8739.8b" } });
    try expectContains(started.text, "from the templates npr7150.2d and nasa-std-8739.8b");
    _ = try tmp.dir.readFileAlloc(testing.io, "standards/nasa-std-8739.8b/tasks.md", a, .limited(1 << 20));
    _ = try tmp.dir.readFileAlloc(testing.io, "docs/swe/sa-rmm.md", a, .limited(1 << 20));
    // the class, given once for each template
    const config = try tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    const given = try std.mem.replaceOwned(u8, a, config, "# \"class\" = \"\"", "\"class\" = \"C\"");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = given });
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems");
    const coverage = (try coverage_command.run(testing.io, a, .{ .common = .{ .root = root } })).text;
    // a group of tasks for each requirement of the class, and no IV&V without the option
    try expectContains(coverage, "performs links to satask items: 0 of 88");
    try testing.expect(std.mem.find(u8, coverage, "ivv-performs") == null);
}

// req: templates.nasa-std-7009b, render.generated.list
test "models and simulations under NASA-STD-7009B, with their factors in a list" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);

    try testing.expectEqual(.ok, (try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"nasa-std-7009b"} })).status);
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems");
    try expectContains((try coverage_command.run(testing.io, a, .{ .common = .{ .root = root } })).text, "meets links to ms items: 0 of 42");

    // `list model columns=...`: the example model with its criticality
    const out_dir = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(testing.io, a, .{ .common = .{ .root = root }, .out = out_dir })).status);
    const page = try tmp.dir.readFileAlloc(testing.io, "out/docs/swe/models.md", a, .limited(1 << 20));
    try expectContains(page, "| Item | Status | Consequence | Influence | Criticality | Intended_use |\n");
    try expectContains(page, "[`MDL-001`](#MDL-001) | planned | III | 4 | red | Predict the peak load on the bracket during ascent |");
}

// req: templates.nist-ai-rmf, render.generated.list
test "AI risk management under the NIST AI RMF, with its inventory in a list" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);

    try testing.expectEqual(.ok, (try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"nist-ai-rmf"} })).status);
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems");
    // the 72 subcategories, each expected to be addressed by a row of the profile
    try expectContains((try coverage_command.run(testing.io, a, .{ .common = .{ .root = root } })).text, "ai-rmf-addresses links to ai-rmf items: 0 of 72");

    const out_dir = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(testing.io, a, .{ .common = .{ .root = root }, .out = out_dir })).status);
    const page = try tmp.dir.readFileAlloc(testing.io, "out/docs/swe/ai-inventory.md", a, .limited(1 << 20));
    try expectContains(page, "| Item | Status | Ai_kind | Third_party | Risk_tier | Purpose |\n");
    try expectContains(page, "[`AIS-001`](#AIS-001) | planned | generative | yes | moderate | Summarize anomaly reports for the review board |");
}

// req: templates.npr7150.2d-ai
test "AI in a software project under NPR 7150.2D: the handbook's notes link to its requirements" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);

    const started = try init_command.run(testing.io, a, .{ .root = root, .templates = &.{ "npr7150.2d", "npr7150.2d-ai" } });
    try expectContains(started.text, "from the templates npr7150.2d and npr7150.2d-ai");
    // the class, given once
    const config = try tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    const given = try std.mem.replaceOwned(u8, a, config, "# \"class\" = \"\"", "\"class\" = \"C\"");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = given });
    // the notes' links name requirements of the NPR, so the project checks clean only with it
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems");
    const notes = try tmp.dir.readFileAlloc(testing.io, "standards/npr7150.2d-ai/handbook-ai.md", a, .limited(1 << 20));
    try expectContains(notes, "%ai-note[AIN-003 topic=7.25 section=7.2 bears-on=SWE-219]");
}

// req: templates.npr7120.7a, render.generated.list
test "IT project management under NPR 7120.7A: the matrix is expected of the kind of effort" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);

    try testing.expectEqual(.ok, (try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"npr7120.7a"} })).status);
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems");
    // a project: its chapter and what both kinds share
    try expectContains((try coverage_command.run(testing.io, a, .{ .common = .{ .root = root } })).text, "complies-it links to it-action items: 0 of 134");

    // a service line instead
    const config = try tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    const lined = try std.mem.replaceOwned(u8, a, config, "\"kind\" = \"project\"", "\"kind\" = \"service-line\"");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = lined });
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems");
    try expectContains((try coverage_command.run(testing.io, a, .{ .common = .{ .root = root } })).text, "complies-it links to it-action items: 0 of 39");

    // the reviews in a list
    const out_dir = try std.Io.Dir.path.join(a, &.{ root, "out" });
    try testing.expectEqual(.ok, (try render_command.run(testing.io, a, .{ .common = .{ .root = root }, .out = out_dir })).status);
    const page = try tmp.dir.readFileAlloc(testing.io, "out/docs/swe/it-life-cycle.md", a, .limited(1 << 20));
    try expectContains(page, "[`ITR-001`](#ITR-001) | SRR | planned | 2027-03-01 | SE DA |");
}

// req: templates.npr7123.1d
test "systems engineering under NPR 7123.1D: its requirements and its reviews" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);

    try testing.expectEqual(.ok, (try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"npr7123.1d"} })).status);
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems");
    try expectContains((try coverage_command.run(testing.io, a, .{ .common = .{ .root = root } })).text, "complies-se links to se items: 0 of 62");
    // the criteria of the 21 reviews, each criterion a part
    const criteria = try tmp.dir.readFileAlloc(testing.io, "standards/npr7123.1d/review-criteria.md", a, .limited(1 << 20));
    try testing.expectEqual(21, std.mem.count(u8, criteria, "\n%criteria[G-"));
    try expectContains(criteria, "- %criteria[.e1] ");
}

// req: templates.includes
test "no two templates have a document of the same name, so templates used together write all of theirs" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var seen: std.StringHashMapUnmanaged([]const u8) = .empty;
    for (try Template.names(a)) |name| for (try Template.filesOf(a, name, "documents/")) |f| {
        const got = try seen.getOrPut(a, f.path);
        if (got.found_existing) {
            std.debug.print("{s} is in both {s} and {s}\n", .{ f.path, got.value_ptr.*, name });
            return error.TestUnexpectedResult;
        }
        got.value_ptr.* = name;
    };
}

// req: templates.init-options
test "init takes the templates' options, and writes the documents of the templates they bring along" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);

    const wrong = [_][]const []const u8{ &.{"class"}, &.{"class=Z"}, &.{ "class=C", "colour=red" } };
    const said = [_][]const u8{ "--option takes NAME=VALUE", "'Z' is not a value of the option 'class' of 'npr7150.2d'", "no template named has the option 'colour'" };
    for (wrong, said) |options, text| {
        const out = try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"npr7150.2d"}, .options = options });
        try testing.expectEqual(.misuse, out.status);
        try expectContains(out.text, text);
    }
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, ".skein", .{}));

    const started = try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"npr7150.2d"}, .options = &.{ "class=C", "program=space-flight" } });
    try testing.expectEqual(.ok, started.status);
    try testing.expect(std.mem.find(u8, started.text, "needs the option") == null);
    const config = try tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    try expectContains(config, "\n\"class\" = \"C\"\n");
    try expectContains(config, "\n\"program\" = \"space-flight\"\n");
    // brought along: software assurance, with the safety-criticality determination, and the NPRs of a space flight project
    for ([_][]const u8{ "docs/swe/safety-criticality.md", "docs/swe/pm-compliance.md", "docs/swe/se-compliance.md" }) |p| {
        _ = try tmp.dir.readFileAlloc(testing.io, p, a, .limited(1 << 16));
    }
    const checked = (try check_command.run(testing.io, a, .{ .root = root })).text;
    try expectContains(checked, "no problems");
    try testing.expect(std.mem.find(u8, checked, "brings along") == null);
}

test "NPR 7150.2D brings along the standards it defers to, by its options" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);
    try testing.expectEqual(.ok, (try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"npr7150.2d"} })).status);
    const config = try tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    const set = struct {
        fn f(dir: std.Io.Dir, al: std.mem.Allocator, base: []const u8, options: []const u8) !void {
            try dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = try std.mem.replaceOwned(u8, al, base, "# \"class\" = \"\"", options) });
        }
    }.f;

    // class C: software assurance and the safety-critical determination come along
    try set(tmp.dir, a, config, "\"class\" = \"C\"");
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "the template nasa-std-8739.8b, which npr7150.2d brings along, has none of its 6 documents in docs/swe/");
    try expectContains((try template_command.run(testing.io, a, .{ .common = .{ .root = root }, .what = .documents })).text, "6 documents of nasa-std-8739.8b, which npr7150.2d brings along");
    _ = try tmp.dir.readFileAlloc(testing.io, "docs/swe/safety-criticality.md", a, .limited(1 << 16));
    _ = try tmp.dir.readFileAlloc(testing.io, "standards/nasa-std-8739.8b/tasks.md", a, .limited(1 << 20));
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems");

    // a crewed space flight project with models and simulations: all of them
    var all = try std.mem.replaceOwned(u8, a, config, "\"program\" = \"none\"", "\"program\" = \"space-flight\"");
    all = try std.mem.replaceOwned(u8, a, all, "\"models-and-simulations\" = \"false\"", "\"models-and-simulations\" = \"true\"");
    all = try std.mem.replaceOwned(u8, a, all, "\"crewed\" = \"false\"", "\"crewed\" = \"true\"");
    try set(tmp.dir, a, all, "\"class\" = \"A\"");
    try expectContains((try template_command.run(testing.io, a, .{ .common = .{ .root = root }, .what = .documents })).text, "of npr7120.5f, which npr7150.2d brings along");
    for ([_][]const u8{ "npr7120.5f", "npr7123.1d", "nasa-std-7009b", "human-rating" }) |t| {
        _ = try tmp.dir.readFileAlloc(testing.io, try a.print("standards/{s}/.gitignore", .{t}), a, .limited(1 << 16));
    }
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems");

    // class F (business IT) is not under NASA-STD-8739.8's tasks
    var tmp2 = testing.tmpDir(.{});
    defer tmp2.cleanup();
    const root2 = try rootOf(a, tmp2);
    try testing.expectEqual(.ok, (try init_command.run(testing.io, a, .{ .root = root2, .templates = &.{"npr7150.2d"} })).status);
    try set(tmp2.dir, a, config, "\"class\" = \"F\"");
    try testing.expect(std.mem.find(u8, (try check_command.run(testing.io, a, .{ .root = root2 })).text, "brings along") == null);

    const shown = (try template_command.run(testing.io, a, .{ .what = .show, .name = "npr7150.2d" })).text;
    try expectContains(shown, "Brings along:\n  nasa-std-8739.8b, when class is A or B or C or D or E: SWE-022");
}

test "the templates' documents in the directory [project] documents names" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);
    try testing.expectEqual(.ok, (try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"npr7150.2d"} })).status);
    var config = try tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    config = try std.mem.replaceOwned(u8, a, config, "# \"class\" = \"\"", "\"class\" = \"C\"");
    config = try std.mem.replaceOwned(u8, a, config, "[project]\n", "[project]\ndocuments = \"plans/\"\n");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = config });

    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "the template nasa-std-8739.8b, which npr7150.2d brings along, has none of its 6 documents in plans/");
    try expectContains((try template_command.run(testing.io, a, .{ .common = .{ .root = root }, .what = .documents })).text, "documents of nasa-std-8739.8b, which npr7150.2d brings along");
    _ = try tmp.dir.readFileAlloc(testing.io, "plans/safety-criticality.md", a, .limited(1 << 16));
    try testing.expectError(error.FileNotFound, tmp.dir.readFileAlloc(testing.io, "docs/swe/safety-criticality.md", a, .limited(1 << 16)));
    try testing.expect(std.mem.find(u8, (try check_command.run(testing.io, a, .{ .root = root })).text, "brings along") == null);
}

test "a project that names no place for its documents and has them in docs/, as before v0.3.0, keeps them there" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);
    try testing.expectEqual(.ok, (try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"npr7150.2d"} })).status);
    // the documents where an older skein wrote them
    try tmp.dir.rename("docs", tmp.dir, "old", testing.io);
    try tmp.dir.rename("old/swe", tmp.dir, "docs", testing.io);
    var config = try tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    config = try std.mem.replaceOwned(u8, a, config, "# \"class\" = \"\"", "\"class\" = \"C\"");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = config });
    // safety-criticality.md is the one document of nasa-std-8739.8b already there
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "docs/safety-criticality.md", .data = "# Safety\n" });

    const checked = (try check_command.run(testing.io, a, .{ .root = root })).text;
    try expectContains(checked, "the documents of npr7150.2d and nasa-std-8739.8b are in docs/, where they were before v0.3.0: move them to docs/swe/, or give documents = \"docs\" in [project]");
    try testing.expect(std.mem.find(u8, checked, "brings along") == null);
    // the others are written beside them, and none twice
    try expectContains((try template_command.run(testing.io, a, .{ .common = .{ .root = root }, .what = .documents })).text, "5 documents of nasa-std-8739.8b, which npr7150.2d brings along");
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "docs/swe", .{}));
    _ = try tmp.dir.readFileAlloc(testing.io, "docs/sa-rmm.md", a, .limited(1 << 20));

    // a template with any of its documents in docs/swe/ has moved: an index.md of the user documentation is not its
    try tmp.dir.createDirPath(testing.io, "docs/swe");
    try tmp.dir.rename("docs/srs.md", tmp.dir, "docs/swe/srs.md", testing.io);
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "the documents of nasa-std-8739.8b are in docs/");

    // given the place, no warning
    config = try std.mem.replaceOwned(u8, a, config, "[project]\n", "[project]\ndocuments = \"docs\"\n");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = config });
    try testing.expect(std.mem.find(u8, (try check_command.run(testing.io, a, .{ .root = root })).text, "before v0.3.0") == null);
}

// req: templates.standards-provided
test "a template's standards come from skein, kept out of git, and a copy of them is told it can go" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);

    try testing.expectEqual(.ok, (try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"npr7123.1d"} })).status);
    const config = try tmp.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    try testing.expect(std.mem.find(u8, config, "standards/") == null);
    try expectContains(try tmp.dir.readFileAlloc(testing.io, "standards/npr7123.1d/.gitignore", a, .limited(1 << 16)), "\n*\n");
    // read as a read-only source, though the configuration names none
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems");
    try expectContains((try coverage_command.run(testing.io, a, .{ .common = .{ .root = root } })).text, "complies-se links to se items: 0 of 62");
    // gone, it is written again
    try tmp.dir.deleteTree(testing.io, "standards");
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems");
    _ = try tmp.dir.readFileAlloc(testing.io, "standards/npr7123.1d/requirements.md", a, .limited(1 << 20));

    // a project that named the source itself keeps its copy, and is told when it is unchanged
    try tmp.dir.deleteFile(testing.io, "standards/npr7123.1d/.gitignore");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = try a.print("{s}\n[[sources]]\npath = \"standards/npr7123.1d\"\nread_only = true\n", .{config}) });
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "standards/npr7123.1d is the template npr7123.1d's own text, unchanged: skein provides it, so the directory and its [[sources]] can go");
    const req = try tmp.dir.readFileAlloc(testing.io, "standards/npr7123.1d/requirements.md", a, .limited(1 << 20));
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "standards/npr7123.1d/requirements.md", .data = try a.print("{s}\nA note of the project's.\n", .{req}) });
    try testing.expect(std.mem.find(u8, (try check_command.run(testing.io, a, .{ .root = root })).text, "can go") == null);
}

// req: templates.human-rating
test "human-rating under NPR 8705.2C and NASA-STD-8719.29, alone and with NPR 7150.2D" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);

    try testing.expectEqual(.ok, (try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"human-rating"} })).status);
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems");
    const coverage = (try coverage_command.run(testing.io, a, .{ .common = .{ .root = root } })).text;
    try expectContains(coverage, "complies-hr links to hrc items: 0 of ");
    try expectContains(coverage, "complies-hr links to hr items: 0 of ");
    const npr = try tmp.dir.readFileAlloc(testing.io, "standards/human-rating/npr8705.2c.md", a, .limited(1 << 20));
    try expectContains(npr, "%hrc[HRC-2.2.2 srr=I sdr=U pdr=U cdr=U orr=U title=");
    try expectContains(npr, "- %hrc[.a] A list of the significant risk contributors");
    const std_text = try tmp.dir.readFileAlloc(testing.io, "standards/human-rating/nasa-std-8719.29.md", a, .limited(1 << 20));
    try expectContains(std_text, "%hr[HR-4.3.1] The space system shall provide at least single failure tolerance");

    var tmp2 = testing.tmpDir(.{});
    defer tmp2.cleanup();
    const root2 = try rootOf(a, tmp2);
    try testing.expectEqual(.ok, (try init_command.run(testing.io, a, .{ .root = root2, .templates = &.{ "npr7150.2d", "human-rating" } })).status);
    // class A: the software of a crewed system
    const config = try tmp2.dir.readFileAlloc(testing.io, ".skein/config.toml", a, .limited(1 << 16));
    try tmp2.dir.writeFile(testing.io, .{ .sub_path = ".skein/config.toml", .data = try std.mem.replaceOwned(u8, a, config, "# \"class\" = \"\"", "\"class\" = \"A\"") });
    try expectContains((try check_command.run(testing.io, a, .{ .root = root2 })).text, "no problems");
}

// req: templates.npr7120.5f
test "program and project management under NPR 7120.5F, with NPR 7123.1D" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);

    try testing.expectEqual(.ok, (try init_command.run(testing.io, a, .{ .root = root, .templates = &.{ "npr7120.5f", "npr7123.1d" } })).status);
    try expectContains((try check_command.run(testing.io, a, .{ .root = root })).text, "no problems");
    const coverage = (try coverage_command.run(testing.io, a, .{ .common = .{ .root = root } })).text;
    try expectContains(coverage, "complies-pm links to pm items: 0 of 51");
    try expectContains(coverage, "complies-se links to se items: 0 of 62");
}

test "eject writes the template's files into .skein/ and keeps the project's own" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try rootOf(a, tmp);
    _ = try init_command.run(testing.io, a, .{ .root = root, .templates = &.{"langspec"} });
    try tmp.dir.createDirPath(testing.io, ".skein/types");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ".skein/types/rule.toml", .data = "description = \"Ours\"\ncategories = [\"syntax\"]\n" });

    const ejected = try template_command.run(testing.io, a, .{ .common = .{ .root = root }, .what = .eject, .name = "langspec" });
    try testing.expectEqual(.ok, ejected.status);
    try expectContains(ejected.text, "6 files of 'langspec' written");
    try expectContains(ejected.text, "1 the project has already, left as it is");
    const rule = try tmp.dir.readFileAlloc(testing.io, ".skein/types/rule.toml", a, .limited(1 << 16));
    try expectContains(rule, "Ours");
    _ = try tmp.dir.readFileAlloc(testing.io, ".skein/links/shows.toml", a, .limited(1 << 16));

    const unused = try template_command.run(testing.io, a, .{ .common = .{ .root = root }, .what = .eject, .name = "other" });
    try testing.expectEqual(.misuse, unused.status);
    try expectContains(unused.text, "does not use the template 'other'");
}

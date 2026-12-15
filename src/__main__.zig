// implements: DES-001

const std = @import("std");

const approve = @import("commands/approve.zig");
const check = @import("commands/check.zig");
const diff = @import("commands/diff.zig");
const exporter = @import("commands/export.zig");
const import_csv = @import("commands/import_csv.zig");
const import_gitlab = @import("commands/import_gitlab.zig");
const import_jama = @import("commands/import_jama.zig");
const import_taskjuggler = @import("commands/import_taskjuggler.zig");
const jama_publish = @import("commands/jama.zig");
const import_reqif = @import("import/reqif.zig");
const lsp = @import("commands/lsp.zig");
const mcp = @import("commands/mcp.zig");
const agents = @import("commands/agents.zig");
const import_doorstop = @import("commands/import_doorstop.zig");
const coverage = @import("commands/coverage.zig");
const load = @import("commands/load.zig");
const cost = @import("commands/cost.zig");
const schedule = @import("commands/schedule.zig");
const migrate = @import("commands/migrate.zig");
const gitlab_publish = @import("commands/gitlab_publish.zig");
const time_spent = @import("commands/time.zig");
const journal = @import("commands/journal.zig");
const overlay = @import("commands/overlay.zig");
const apply = @import("commands/apply.zig");
const mirror = @import("commands/mirror.zig");
const publish = @import("commands/publish.zig");
const rewrite_refs = @import("commands/rewrite_refs.zig");
const sync = @import("commands/sync.zig");
const cli = @import("cli.zig");
const move = @import("commands/move.zig");
const new = @import("commands/new.zig");
const link = @import("commands/link.zig");
const baseline = @import("commands/baseline.zig");
const examples = @import("commands/examples.zig");
const template = @import("commands/template.zig");
const init_command = @import("commands/init.zig");
const pin = @import("commands/pin.zig");
const render = @import("commands/render.zig");
const serve = @import("commands/serve.zig");
const api = @import("commands/api.zig");
const result = @import("commands/result.zig");
const review = @import("commands/review.zig");
const trace = @import("commands/trace.zig");
const completing = @import("commands/complete.zig");
const env = @import("env.zig");
const stdio = @import("stdio.zig");
const Workspace = @import("commands/Workspace.zig");

const version = @import("build_options").version;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(arena);
    env.map = init.environ_map;

    const outcome: Workspace.Outcome = switch (try cli.parse(arena, argv[1..])) {
        .help => .{ .text = cli.usage },
        .command_help => |name| .{ .text = try cli.helpOf(arena, name) },
        .version => .{ .text = version ++ "\n" },
        .completion => |shell| completing.script(shell),
        .complete => try completing.fromStdin(arena, io),
        .check => |options| try check.runFormatted(arena, io, options),
        .review => |options| try review.run(arena, io, options, .from),
        .clear => |options| try review.run(arena, io, options, .to),
        .approve => |options| try approve.run(arena, io, options),
        .result => |options| try result.run(arena, io, options),
        .diff => |options| try diff.run(arena, io, options),
        .exporting => |options| try exporter.run(arena, io, options),
        .render => |options| try render.run(arena, io, options),
        .serve => |options| std.process.exit(try serve.serve(init.gpa, io, options)),
        .api => |options| try api.run(init.gpa, arena, io, options),
        .move => |options| try move.run(arena, io, options),
        .new => |options| try new.run(arena, io, options),
        .link => |options| try link.run(arena, io, options),
        .baseline => |options| try baseline.run(arena, io, options),
        .pin => |options| try pin.run(arena, io, options),
        .examples => |options| try examples.run(arena, io, options),
        .template => |options| try template.run(arena, io, options),
        .init => |options| try init_command.run(arena, io, options),
        .lsp => std.process.exit(try lsp.serve(init.gpa, io, version)),
        .mcp => |root| std.process.exit(try mcp.serve(init.gpa, io, version, root)),
        .agents => |options| try agents.run(arena, io, options),
        .import => |options| switch (options.format) {
            .doorstop => try import_doorstop.run(arena, io, options),
            .csv => try import_csv.run(arena, io, options),
            .reqif => try import_csv.importRows(arena, io, options, "reqif", import_reqif.rows),
            .@"gitlab-requirements" => try import_gitlab.run(arena, io, options),
            .jama => try import_jama.run(arena, io, options),
            .taskjuggler => try import_taskjuggler.run(arena, io, options),
        },
        .trace => |options| try trace.run(io, arena, options),
        .coverage => |options| try coverage.run(arena, io, options),
        .load => |options| try load.run(arena, io, options),
        .cost => |options| try cost.run(arena, io, options),
        .schedule => |options| try schedule.run(arena, io, options),
        .migrate => |options| try migrate.run(arena, io, options),
        .gitlab_requirements => |options| try gitlab_publish.run(arena, io, options),
        .jama => |options| try jama_publish.run(arena, io, options),
        .time => |options| try time_spent.run(io, arena, options),
        .overlay => |options| try overlay.run(arena, io, options),
        .journal => |options| try journal.run(arena, io, options),
        .apply => |options| try apply.run(arena, io, options),
        .mirror => |options| try mirror.run(arena, io, options),
        .sync => |options| try sync.run(arena, io, options),
        .publish => |options| try publish.run(arena, io, options),
        .rewrite_refs => |options| try rewrite_refs.run(arena, io, options),
        .unknown => |name| .{
            .text = try arena.print("skein: unknown command '{s}'\n\n{s}", .{ name, cli.usage }),
            .status = .misuse,
        },
        .misuse => |problem| .{
            .text = try arena.print("skein: {s}\n\n{s}", .{ problem, cli.usage }),
            .status = .misuse,
        },
    };
    if (outcome.status == .ok) return stdio.stdout().writeStreamingAll(io, outcome.text);
    if (outcome.to_stdout) {
        try stdio.stdout().writeStreamingAll(io, outcome.text);
        std.process.exit(@backingInt(outcome.status));
    }
    try stdio.stderr().writeStreamingAll(io, outcome.text);
    std.process.exit(@backingInt(outcome.status));
}

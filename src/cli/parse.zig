//! The parser of the command line: which command, with which options, the
//! arguments ask for.

const std = @import("std");

const Results = @import("../results/Results.zig");
const opts = @import("options.zig");

const Api = opts.Api;
const Check = opts.Check;
const Command = opts.Command;
const Common = opts.Common;
const Export = opts.Export;
const Import = opts.Import;
const Render = opts.Render;
const Review = opts.Review;
const Serve = opts.Serve;
const TemplateCommand = opts.TemplateCommand;

/// Every option, whether a value follows it, and whether it may be given
/// more than once (each value then counts)
const options = [_]struct { name: []const u8, takes_value: bool, repeatable: bool = false }{
    .{ .name = "--root", .takes_value = true },
    .{ .name = "--json", .takes_value = false },
    .{ .name = "--baseline", .takes_value = true },
    .{ .name = "--markdown", .takes_value = false },
    .{ .name = "--profile", .takes_value = true },
    .{ .name = "--all", .takes_value = false },
    .{ .name = "--by", .takes_value = true },
    .{ .name = "--on", .takes_value = true },
    .{ .name = "--type", .takes_value = true },
    .{ .name = "--to", .takes_value = true },
    .{ .name = "--id-column", .takes_value = true },
    .{ .name = "--text-column", .takes_value = true },
    .{ .name = "--replace", .takes_value = false },
    .{ .name = "--out", .takes_value = true },
    .{ .name = "--format", .takes_value = true },
    .{ .name = "--message", .takes_value = true },
    .{ .name = "--headings-as-text", .takes_value = false },
    .{ .name = "--status-from", .takes_value = true },
    .{ .name = "--verification-from", .takes_value = true },
    .{ .name = "--current", .takes_value = false },
    .{ .name = "--working", .takes_value = false },
    .{ .name = "--offline", .takes_value = false },
    .{ .name = "--alias", .takes_value = false },
    .{ .name = "--no-alias", .takes_value = false },
    .{ .name = "--results", .takes_value = true, .repeatable = true },
    .{ .name = "--note", .takes_value = true },
    .{ .name = "--implementation", .takes_value = true },
    .{ .name = "--implementation-version", .takes_value = true },
    .{ .name = "--gitlab-requirements", .takes_value = true },
    .{ .name = "--jama-type", .takes_value = true },
    .{ .name = "--editions", .takes_value = false },
    .{ .name = "--controlled", .takes_value = false },
    .{ .name = "--edit", .takes_value = false },
    .{ .name = "--wasm", .takes_value = true },
    // the former `skein level --write`, so that it hears that level is gone
    .{ .name = "--write", .takes_value = false },
    .{ .name = "--single-file", .takes_value = false },
    .{ .name = "--from-pull-request", .takes_value = true },
    .{ .name = "--evidence", .takes_value = true, .repeatable = true },
    .{ .name = "--as", .takes_value = true },
    .{ .name = "--sign", .takes_value = false },
    .{ .name = "--template", .takes_value = true, .repeatable = true },
    .{ .name = "--option", .takes_value = true, .repeatable = true },
    .{ .name = "--remove", .takes_value = false },
    .{ .name = "--dry-run", .takes_value = false },
    .{ .name = "--archive-outside", .takes_value = false },
    .{ .name = "--force", .takes_value = false },
    .{ .name = "--skill", .takes_value = false },
    .{ .name = "--file", .takes_value = true },
    .{ .name = "--url", .takes_value = true },
    .{ .name = "--port", .takes_value = true },
    .{ .name = "--issuer", .takes_value = true },
    .{ .name = "--session-hours", .takes_value = true },
    .{ .name = "--session-days", .takes_value = true },
    .{ .name = "--proxy", .takes_value = true, .repeatable = true },
    .{ .name = "--email-header", .takes_value = true },
    .{ .name = "--user-header", .takes_value = true },
    .{ .name = "--sign-in", .takes_value = true },
    .{ .name = "--listen", .takes_value = true },
    .{ .name = "--as-of", .takes_value = true },
    .{ .name = "--today", .takes_value = false },
    .{ .name = "--scenario", .takes_value = true },
};

/// The command `args` (without the program's name) ask for; help when
/// there are none. What it returns is allocated in `arena` or points
/// into `args`.
pub fn parse(arena: std.mem.Allocator, args: []const []const u8) std.mem.Allocator.Error!Command {
    return parseWith(arena, args, null);
}

/// The options the command `words` name allows (`import csv`: its format
/// too), as its parser checks them; none for a command that takes none
pub fn optionsOf(arena: std.mem.Allocator, words: []const []const u8) std.mem.Allocator.Error![]const []const u8 {
    var allowed: []const []const u8 = &.{};
    _ = try parseWith(arena, words, &allowed);
    return allowed;
}

/// Whether the option `name` takes a value; null when there is no such option
pub fn takesValue(name: []const u8) ?bool {
    for (options) |option| {
        if (eql(option.name, name)) return option.takes_value;
    }
    return null;
}

/// `parse`; with `capture`, the options the command allows are put there,
/// and nothing past them is read
fn parseWith(arena: std.mem.Allocator, args: []const []const u8, capture: ?*[]const []const u8) std.mem.Allocator.Error!Command {
    if (args.len == 0) return .help;
    const name = args[0];
    // what a shell's completion asks for: the words come on standard input
    if (eql(name, "__complete")) return .complete;
    // nothing may follow them: an argument would be ignored (cli.options)
    if (eql(name, "help") or eql(name, "--help") or eql(name, "-h")) return if (args.len > 1) .{ .misuse = "help takes no arguments" } else .help;
    if (eql(name, "version") or eql(name, "--version")) return if (args.len > 1) .{ .misuse = "version takes no arguments" } else .version;
    // `skein CMD --help`, wherever it is among the arguments (#412)
    for (args[1..]) |arg| if (eql(arg, "--help") or eql(arg, "-h")) return .{ .command_help = name };
    if (eql(name, "lsp")) {
        // `--stdio` is what editors pass to pick the only transport there is
        for (args[1..]) |arg| {
            if (!eql(arg, "--stdio")) return .{ .misuse = "lsp takes no arguments" };
        }
        return .lsp;
    }

    var p: Parsed = .{ .arena = arena, .command = name, .capture = capture };
    if (try p.read(args[1..])) |problem| return .{ .misuse = problem };
    if (p.flag("--current") and p.flag("--working")) return .{ .misuse = "give --current or --working, not both" };
    const common: Common = .{
        .root = p.value("--root") orelse ".",
        .state = if (p.flag("--working")) .working else if (p.flag("--current")) .current else .recorded,
        .offline = p.flag("--offline"),
        .scenario = p.value("--scenario"),
    };
    const words = p.words.items;

    if (eql(name, "completion")) {
        if (try p.allow(&.{})) |problem| return .{ .misuse = problem };
        const shells = "completion: bash, zsh, fish or powershell";
        if (words.len != 1) return .{ .misuse = shells };
        return .{ .completion = std.meta.stringToEnum(opts.Shell, words[0]) orelse return .{ .misuse = shells } };
    }
    if (eql(name, "mcp")) {
        if (try p.allow(&.{"--root"})) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "mcp takes no items" };
        return .{ .mcp = common.root };
    }
    if (eql(name, "agents")) {
        if (try p.allow(&.{ "--root", "--skill", "--file" })) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "agents takes no items" };
        return .{ .agents = .{ .common = common, .skill = p.flag("--skill"), .file = p.value("--file") } };
    }

    if (eql(name, "check")) {
        if (try p.allow(&.{ "--root", "--current", "--working", "--offline", "--format" })) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "check takes no items" };
        const format: Check.Format = if (p.value("--format")) |f| std.meta.stringToEnum(Check.Format, f) orelse
            return .{ .misuse = "check: the formats are text, github and gitlab" } else .text;
        return .{ .check = .{ .common = common, .format = format } };
    }
    if (eql(name, "template")) {
        if (try p.allow(&.{"--root"})) |problem| return .{ .misuse = problem };
        const forms = "template: list, show NAME, eject NAME, or documents";
        if (words.len == 0) return .{ .misuse = forms };
        const what = std.meta.stringToEnum(TemplateCommand.What, words[0]) orelse return .{ .misuse = forms };
        if ((what != .list and what != .documents) != (words.len == 2) or words.len > 2) return .{ .misuse = forms };
        return .{ .template = .{ .common = common, .what = what, .name = if (words.len == 2) words[1] else null } };
    }
    if (eql(name, "init")) {
        if (try p.allow(&.{ "--root", "--template", "--option" })) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "init takes no items" };
        return .{ .init = .{ .root = p.value("--root") orelse ".", .templates = try p.values("--template"), .options = try p.values("--option") } };
    }
    if (eql(name, "examples")) {
        if (try p.allow(&.{ "--root", "--out" })) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "examples takes no items" };
        const out = p.value("--out") orelse return .{ .misuse = "examples: say where the files go, with --out DIR" };
        return .{ .examples = .{ .common = common, .out = out } };
    }
    if (eql(name, "pin")) {
        if (try p.allow(&.{ "--root", "--offline" })) |problem| return .{ .misuse = problem };
        if (words.len > 2) return .{ .misuse = "pin takes a repository, and a commit of it" };
        return .{ .pin = .{ .common = common, .name = if (words.len > 0) words[0] else null, .revision = if (words.len == 2) words[1] else null } };
    }
    if (eql(name, "trace")) {
        if (try p.allow(&.{ "--root", "--json", "--current", "--working", "--offline", "--results", "--implementation", "--implementation-version", "--scenario" })) |problem| return .{ .misuse = problem };
        if (words.len != 1) return .{ .misuse = "trace takes one item" };
        return .{ .trace = .{ .common = common, .id = words[0], .json = p.flag("--json"), .results = try p.results() } };
    }
    if (eql(name, "coverage")) {
        if (try p.allow(&.{ "--root", "--json", "--markdown", "--profile", "--current", "--working", "--offline", "--results", "--implementation", "--implementation-version", "--gitlab-requirements" })) |problem| return .{ .misuse = problem };
        if (p.flag("--json") and p.flag("--markdown")) return .{ .misuse = "give --json or --markdown, not both" };
        if (words.len > 0) return .{ .misuse = "coverage takes no items" };
        return .{ .coverage = .{ .common = common, .profile = p.value("--profile"), .json = p.flag("--json"), .markdown = p.flag("--markdown"), .results = try p.results(), .gitlab_requirements = p.value("--gitlab-requirements") } };
    }
    if (eql(name, "overlay")) {
        if (try p.allow(&.{ "--root", "--offline", "--remove" })) |problem| return .{ .misuse = problem };
        const remove = p.flag("--remove");
        if (words.len != 0 and words.len != (if (remove) @as(usize, 2) else 3)) return .{ .misuse = "overlay takes an issue, a field and a value (or, with --remove, an issue and a field), or nothing to list" };
        return .{ .overlay = .{
            .common = common,
            .issue = if (words.len > 0) words[0] else null,
            .field = if (words.len > 1) words[1] else null,
            .value = if (words.len > 2) words[2] else null,
            .remove = remove,
        } };
    }
    if (eql(name, "apply")) {
        if (try p.allow(&.{ "--root", "--offline", "--dry-run", "--force" })) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "apply takes no items" };
        return .{ .apply = .{ .common = common, .dry_run = p.flag("--dry-run"), .force = p.flag("--force") } };
    }
    if (eql(name, "journal")) {
        if (try p.allow(&.{ "--root", "--offline", "--dry-run" })) |problem| return .{ .misuse = problem };
        const direction = (if (words.len > 0) std.meta.stringToEnum(opts.Journal.Direction, words[0]) else null) orelse return .{ .misuse = "journal: post (entries as comments) or take (comments as entries), then the tasks, if not every one" };
        return .{ .journal = .{ .common = common, .direction = direction, .tasks = words[1..], .dry_run = p.flag("--dry-run") } };
    }
    if (eql(name, "mirror")) {
        if (try p.allow(&.{ "--root", "--offline" })) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "mirror takes no items" };
        return .{ .mirror = .{ .common = common } };
    }
    if (eql(name, "sync")) {
        if (try p.allow(&.{ "--root", "--offline", "--dry-run", "--force" })) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "sync takes no items" };
        return .{ .sync = .{ .common = common, .dry_run = p.flag("--dry-run"), .force = p.flag("--force") } };
    }
    if (eql(name, "publish")) {
        if (try p.allow(&.{ "--root", "--offline", "--to", "--url", "--dry-run" })) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "publish takes no items" };
        return .{ .publish = .{ .common = common, .to = p.value("--to"), .url = p.value("--url"), .dry_run = p.flag("--dry-run") } };
    }
    if (eql(name, "rewrite-refs")) {
        if (try p.allow(&.{ "--root", "--offline", "--dry-run" })) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "rewrite-refs takes no items" };
        return .{ .rewrite_refs = .{ .common = common, .dry_run = p.flag("--dry-run") } };
    }
    if (eql(name, "time")) {
        if (try p.allow(&.{ "--root", "--by", "--on", "--note", "--json", "--offline" })) |problem| return .{ .misuse = problem };
        if (words.len != 0 and words.len != 2) return .{ .misuse = "time takes a work item and the hours spent, or nothing for the report" };
        return .{ .time = .{ .common = common, .id = if (words.len == 2) words[0] else null, .hours = if (words.len == 2) words[1] else null, .by = p.value("--by"), .on = p.value("--on"), .note = p.value("--note"), .json = p.flag("--json") } };
    }
    if (eql(name, "gitlab-requirements")) {
        if (try p.allow(&.{ "--root", "--profile", "--dry-run", "--archive-outside" })) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "gitlab-requirements takes no items" };
        if (p.flag("--archive-outside") and p.value("--profile") == null) return .{ .misuse = "gitlab-requirements: --archive-outside needs --profile" };
        return .{ .gitlab_requirements = .{ .common = common, .profile = p.value("--profile"), .dry_run = p.flag("--dry-run"), .archive_outside = p.flag("--archive-outside") } };
    }
    if (eql(name, "jama")) {
        if (try p.allow(&.{ "--root", "--profile", "--dry-run" })) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "jama takes no items" };
        return .{ .jama = .{ .common = common, .profile = p.value("--profile"), .dry_run = p.flag("--dry-run") } };
    }
    if (eql(name, "level")) {
        // removed in 0.3.0 (#382): the schedule books people's time itself
        return .{ .misuse = "level is gone: 'skein schedule' now places work where its people have time, and 'skein load' shows it" };
    }
    if (eql(name, "schedule")) {
        if (try p.allow(&.{ "--root", "--offline", "--as-of", "--today", "--baseline", "--json" })) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "schedule takes no items" };
        if (p.flag("--today") and p.value("--as-of") != null) return .{ .misuse = "give --as-of DATE or --today, not both" };
        return .{ .schedule = .{ .common = common, .as_of = p.value("--as-of"), .today = p.flag("--today"), .baseline = p.value("--baseline"), .json = p.flag("--json") } };
    }
    if (eql(name, "migrate")) {
        if (try p.allow(&.{ "--root", "--offline", "--write", "--single-file" })) |problem| return .{ .misuse = problem };
        if (words.len != 1 or std.meta.stringToEnum(opts.Migrate.What, words[0]) == null) return .{ .misuse = "migrate: what is migrated: plan" };
        return .{ .migrate = .{ .common = common, .write = p.flag("--write"), .single_file = p.flag("--single-file") } };
    }
    if (eql(name, "load") or eql(name, "cost")) {
        if (try p.allow(&.{ "--root", "--json", "--offline", "--scenario" })) |problem| return .{ .misuse = problem };
        const load_options: opts.Load = .{ .common = common, .json = p.flag("--json") };
        if (eql(name, "cost")) return if (words.len > 0) .{ .misuse = "cost takes no items" } else .{ .cost = load_options };
        return if (words.len > 0) .{ .misuse = "load takes no items" } else .{ .load = load_options };
    }
    if (eql(name, "diff") or eql(name, "impact")) {
        const impact = eql(name, "impact");
        if (try p.allow(&.{ "--root", "--json", "--markdown" })) |problem| return .{ .misuse = problem };
        if (p.flag("--json") and p.flag("--markdown")) return .{ .misuse = "give --json or --markdown, not both" };
        if (impact and words.len > 1) return .{ .misuse = "impact takes one commit: it is about the project as it is now" };
        if (words.len > 2) return .{ .misuse = "diff takes one commit or two" };
        return .{ .diff = .{ .common = common, .revisions = words, .impact = impact, .json = p.flag("--json"), .markdown = p.flag("--markdown") } };
    }
    if (eql(name, "export")) {
        if (try p.allow(&.{ "--root", "--profile", "--current", "--working", "--offline", "--out", "--baseline" })) |problem| return .{ .misuse = problem };
        if (words.len > 1) return .{ .misuse = "export takes one thing to export" };
        const what = if (words.len == 0) .json else std.meta.stringToEnum(Export.What, words[0]) orelse
            return .{ .misuse = "export: json, items, links, citations, gitlab-requirements, reqif, tjp or xlsx" };
        const out = p.value("--out");
        if (what == .xlsx and out == null) return .{ .misuse = "export xlsx: say where the workbook goes, with --out FILE" };
        if (what != .xlsx and (out != null or p.value("--baseline") != null)) return .{ .misuse = "export: --out and --baseline are for xlsx; the others go to standard output" };
        return .{ .exporting = .{ .common = common, .what = what, .profile = p.value("--profile"), .out = out, .baseline = p.value("--baseline") } };
    }
    if (eql(name, "baseline")) {
        if (try p.allow(&.{ "--root", "--message", "--offline" })) |problem| return .{ .misuse = problem };
        if (words.len > 1) return .{ .misuse = "baseline takes one name" };
        if (words.len == 0 and p.value("--message") != null) return .{ .misuse = "baseline: a message goes with a name" };
        return .{ .baseline = .{ .common = common, .name = if (words.len == 1) words[0] else null, .message = p.value("--message") } };
    }
    if (eql(name, "link")) {
        if (try p.allow(&.{"--root"})) |problem| return .{ .misuse = problem };
        if (words.len != 3) return .{ .misuse = "link takes the item, the link type, and the item to link to" };
        return .{ .link = .{ .common = common, .from = words[0], .type_name = words[1], .to = words[2] } };
    }
    if (eql(name, "new")) {
        if (try p.allow(&.{ "--root", "--to" })) |problem| return .{ .misuse = problem };
        if (words.len == 0 or words.len > 2) return .{ .misuse = "new takes an item type, and the ID where the type's IDs are not numbered" };
        return .{ .new = .{ .common = common, .type_name = words[0], .id = if (words.len == 2) words[1] else null, .to = p.value("--to") } };
    }
    if (eql(name, "move")) {
        if (try p.allow(&.{ "--root", "--alias", "--no-alias" })) |problem| return .{ .misuse = problem };
        if (words.len != 2) return .{ .misuse = "move takes the ID an item has, and the ID it is to have" };
        if (p.flag("--alias") and p.flag("--no-alias")) return .{ .misuse = "give --alias or --no-alias, not both" };
        const keep: ?bool = if (p.flag("--alias")) true else if (p.flag("--no-alias")) false else null;
        return .{ .move = .{ .common = common, .old = words[0], .new = words[1], .alias = keep } };
    }
    if (eql(name, "render")) {
        if (try p.allow(&.{ "--root", "--out", "--format", "--profile", "--current", "--working", "--offline", "--results", "--implementation", "--implementation-version", "--editions", "--controlled", "--edit", "--wasm", "--scenario" })) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "render takes no items" };
        const format: Render.Format = if (p.value("--format")) |f| std.meta.stringToEnum(Render.Format, f) orelse
            return .{ .misuse = "render: the formats are markdown, html and document" } else .markdown;
        const out = p.value("--out") orelse return .{ .misuse = "render: say where the files go, with --out DIR" };
        if (p.flag("--edit") and (format != .html or p.value("--wasm") == null)) return .{ .misuse = "render --edit: with --format html, and --wasm FILE, skein built for WebAssembly (zig build wasm, or a release's skein-vVERSION-wasm32-wasi.wasm)" };
        if (p.value("--wasm") != null and !p.flag("--edit")) return .{ .misuse = "render --wasm: with --edit" };
        if (p.flag("--controlled") and format != .document) return .{ .misuse = "render --controlled: with --format document" };
        return .{ .render = .{ .common = common, .out = out, .format = format, .profile = p.value("--profile"), .results = try p.results(), .editions = p.flag("--editions"), .controlled = p.flag("--controlled"), .wasm = p.value("--wasm") } };
    }
    if (eql(name, "api")) {
        if (try p.allow(&.{"--root"})) |problem| return .{ .misuse = problem };
        if (words.len < 2 or words.len > 3) return .{ .misuse = "api takes GET or POST, a request's path (page, source, save) and its query" };
        const method: Api.Method = if (eql(words[0], "GET")) .get else if (eql(words[0], "POST")) .post else return .{ .misuse = "api: GET or POST" };
        return .{ .api = .{ .common = common, .method = method, .path = words[1], .query = if (words.len == 3) words[2] else "" } };
    }
    if (eql(name, "serve")) {
        if (try p.allow(&.{ "--root", "--port", "--profile", "--current", "--working", "--offline", "--results", "--implementation", "--implementation-version", "--listen", "--url", "--sign-in", "--user-header", "--email-header", "--proxy", "--issuer", "--session-hours", "--session-days", "--scenario" })) |problem| return .{ .misuse = problem };
        if (words.len > 0) return .{ .misuse = "serve takes no items" };
        const port = if (p.value("--port")) |n| std.fmt.parseInt(u16, n, 10) catch return .{ .misuse = "serve --port: a port's number, as 8080" } else Serve.default_port;
        const sign_in: Serve.SignIn = if (p.value("--sign-in")) |s| std.meta.stringToEnum(Serve.SignIn, s) orelse return .{ .misuse = "serve --sign-in: proxy, forge or oidc" } else .none;
        var o: Serve = .{ .common = common, .port = port, .profile = p.value("--profile"), .results = try p.results(), .url = p.value("--url"), .sign_in = sign_in, .proxies = try p.values("--proxy") };
        if (p.value("--listen")) |l| o.listen = l;
        if (p.value("--user-header")) |h| o.user_header = h;
        if (p.value("--email-header")) |h| o.email_header = h;
        _ = std.Io.net.IpAddress.parse(o.listen, port) catch return .{ .misuse = "serve --listen: an IP address, as 0.0.0.0 or 10.0.0.5" };
        if (!Serve.loopback(o.listen)) {
            if (sign_in == .none) return .{ .misuse = "serve --listen: on an address other than this computer's own, people sign in: give --sign-in proxy, forge or oidc" };
            if (o.url == null) return .{ .misuse = "serve --listen: give --url, the address people reach it at" };
        }
        if (sign_in == .forge and o.url == null) return .{ .misuse = "serve --sign-in forge: give --url, the address the forge sends people back to" };
        o.issuer = p.value("--issuer");
        if (sign_in == .oidc and (o.url == null or o.issuer == null)) return .{ .misuse = "serve --sign-in oidc: give --issuer, the OpenID Connect provider, and --url, the address it sends people back to" };
        const session_misuse: Command = .{ .misuse = "serve --session-hours, --session-days: a whole number above 0, as 12" };
        if (p.value("--session-hours")) |n| o.session_hours = std.fmt.parseInt(u32, n, 10) catch return session_misuse;
        if (p.value("--session-days")) |n| o.session_days = std.fmt.parseInt(u32, n, 10) catch return session_misuse;
        if (o.session_hours == 0 or o.session_days == 0) return session_misuse;
        return .{ .serve = o };
    }
    if (eql(name, "import")) {
        const forms = "import: doorstop DIR..., csv FILE, reqif FILE, taskjuggler FILE or jama PROJECT with --type TYPE --to DIR, or gitlab-requirements FILE";
        if (words.len == 0) return .{ .misuse = forms };
        const format = std.meta.stringToEnum(Import.Format, words[0]) orelse return .{ .misuse = forms };
        switch (format) {
            .doorstop => {
                if (try p.allow(&.{ "--root", "--headings-as-text", "--status-from", "--verification-from" })) |problem| return .{ .misuse = problem };
                if (words.len < 2) return .{ .misuse = "import doorstop: name the directories of the Doorstop documents" };
                return .{ .import = .{
                    .common = common,
                    .format = format,
                    .paths = words[1..],
                    .headings_as_text = p.flag("--headings-as-text"),
                    .status_from = p.value("--status-from"),
                    .verification_from = p.value("--verification-from"),
                } };
            },
            .csv => {
                if (try p.allow(&.{ "--root", "--type", "--to", "--id-column", "--text-column", "--replace" })) |problem| return .{ .misuse = problem };
                if (words.len != 2) return .{ .misuse = "import csv: name one CSV file" };
                return .{ .import = .{
                    .common = common,
                    .format = format,
                    .paths = words[1..],
                    .item_type = p.value("--type"),
                    .to = p.value("--to"),
                    .id_column = p.value("--id-column"),
                    .text_column = p.value("--text-column"),
                    .replace = p.flag("--replace"),
                } };
            },
            .reqif => {
                if (try p.allow(&.{ "--root", "--type", "--to", "--replace" })) |problem| return .{ .misuse = problem };
                if (words.len != 2) return .{ .misuse = "import reqif: name one ReqIF file" };
                return .{ .import = .{ .common = common, .format = format, .paths = words[1..], .item_type = p.value("--type"), .to = p.value("--to"), .replace = p.flag("--replace") } };
            },
            .jama => {
                if (try p.allow(&.{ "--root", "--type", "--to", "--replace", "--jama-type" })) |problem| return .{ .misuse = problem };
                if (words.len != 2) return .{ .misuse = "import jama: name the Jama project by its id" };
                return .{ .import = .{ .common = common, .format = format, .paths = words[1..], .item_type = p.value("--type"), .to = p.value("--to"), .replace = p.flag("--replace"), .jama_type = p.value("--jama-type") } };
            },
            .taskjuggler => {
                if (try p.allow(&.{ "--root", "--type", "--to", "--replace" })) |problem| return .{ .misuse = problem };
                if (words.len != 2) return .{ .misuse = "import taskjuggler: name one TaskJuggler project file" };
                return .{ .import = .{ .common = common, .format = format, .paths = words[1..], .item_type = p.value("--type"), .to = p.value("--to"), .replace = p.flag("--replace") } };
            },
            .@"gitlab-requirements" => {
                if (try p.allow(&.{"--root"})) |problem| return .{ .misuse = problem };
                if (words.len != 2) return .{ .misuse = "import gitlab-requirements: name the CSV file GitLab exported" };
                return .{ .import = .{ .common = common, .format = format, .paths = words[1..] } };
            },
        }
    }
    if (eql(name, "review") or eql(name, "clear")) {
        if (try p.allow(&.{ "--root", "--all" })) |problem| return .{ .misuse = problem };
        if (p.flag("--all") == (words.len > 0)) return .{ .misuse = "name the items, or give --all" };
        const review: Review = .{ .common = common, .ids = words, .all = p.flag("--all") };
        return if (eql(name, "review")) .{ .review = review } else .{ .clear = review };
    }
    if (eql(name, "result")) {
        if (try p.allow(&.{ "--root", "--by", "--on", "--note", "--implementation", "--evidence" })) |problem| return .{ .misuse = problem };
        if (words.len != 2) return .{ .misuse = "result takes the item and how it went: pass, fail or skip" };
        const outcome = std.meta.stringToEnum(Results.Outcome, words[1]) orelse return .{ .misuse = "result: pass, fail or skip" };
        return .{ .result = .{ .common = common, .id = words[0], .outcome = outcome, .by = p.value("--by"), .on = p.value("--on"), .note = p.value("--note"), .implementation = p.value("--implementation"), .evidence = try p.values("--evidence") } };
    }
    if (eql(name, "approve")) {
        if (try p.allow(&.{ "--root", "--by", "--on", "--from-pull-request", "--as", "--sign" })) |problem| return .{ .misuse = problem };
        if (p.value("--from-pull-request")) |n| {
            if (words.len > 0 or p.flag("--by") or p.flag("--on") or p.flag("--as") or p.flag("--sign")) return .{ .misuse = "approve --from-pull-request takes the pull request's number alone" };
            const number = std.fmt.parseInt(u64, std.mem.trimStart(u8, n, "#"), 10) catch return .{ .misuse = "approve --from-pull-request: the number of a pull request" };
            return .{ .approve = .{ .common = common, .ids = &.{}, .from_pull_request = number } };
        }
        if (words.len == 0) return .{ .misuse = "name the items to approve" };
        return .{ .approve = .{ .common = common, .ids = words, .by = p.value("--by"), .on = p.value("--on"), .as = p.value("--as"), .sign = p.flag("--sign") } };
    }
    return .{ .unknown = name };
}

/// The arguments after the command's name, sorted out
const Parsed = struct {
    arena: std.mem.Allocator,
    command: []const u8,
    given: std.ArrayList(Given) = .empty,
    /// what is not an option
    words: std.ArrayList([]const u8) = .empty,
    /// where `allow` puts the options it is given, instead of checking them
    capture: ?*[]const []const u8 = null,

    const Given = struct { name: []const u8, value: []const u8 = "" };

    /// What is wrong with `args`, if anything
    fn read(self: *Parsed, args: []const []const u8) !?[]const u8 {
        var i: usize = 0;
        next: while (i < args.len) : (i += 1) {
            const arg = args[i];
            // `-v` is no word but an option skein does not have; `-` and `-2` are words
            if (arg.len > 1 and arg[0] == '-' and arg[1] != '-' and std.ascii.isAlphabetic(arg[1])) return try self.arena.print("unknown option {s}", .{arg});
            if (!std.mem.startsWith(u8, arg, "--")) {
                try self.words.append(self.arena, arg);
                continue;
            }
            for (options) |option| {
                if (!eql(option.name, arg)) continue;
                if (!option.takes_value) {
                    try self.given.append(self.arena, .{ .name = option.name });
                    continue :next;
                }
                i += 1;
                if (i == args.len) return try self.arena.print("{s} needs a value after it", .{arg});
                // `--root --json` is a forgotten value, not a root named --json
                if (std.mem.startsWith(u8, args[i], "--")) return try self.arena.print("{s} needs a value after it, not the option {s}", .{ arg, args[i] });
                if (!option.repeatable and self.value(option.name) != null) return try self.arena.print("{s} is given twice", .{arg});
                try self.given.append(self.arena, .{ .name = option.name, .value = args[i] });
                continue :next;
            }
            return try self.arena.print("unknown option {s}", .{arg});
        }
        return null;
    }

    fn value(self: *const Parsed, name: []const u8) ?[]const u8 {
        for (self.given.items) |g| {
            if (eql(g.name, name)) return g.value;
        }
        return null;
    }

    fn flag(self: *const Parsed, name: []const u8) bool {
        return self.value(name) != null;
    }

    /// Every value of an option that may be given more than once
    fn values(self: *const Parsed, name: []const u8) ![]const []const u8 {
        var out: std.ArrayList([]const u8) = .empty;
        for (self.given.items) |g| {
            if (eql(g.name, name)) try out.append(self.arena, g.value);
        }
        return out.items;
    }

    /// `--results`, and what produced those that name nothing
    fn results(self: *const Parsed) !Results.Given {
        return .{ .files = try self.values("--results"), .implementation = self.value("--implementation"), .version = self.value("--implementation-version") };
    }

    /// What is wrong when an option other than `allowed` was given
    fn allow(self: *const Parsed, allowed: []const []const u8) !?[]const u8 {
        if (self.capture) |c| {
            c.* = allowed;
            return "";
        }
        next: for (self.given.items) |g| {
            for (allowed) |a| {
                if (eql(a, g.name)) continue :next;
            }
            return try self.arena.print("{s} does not go with {s}", .{ g.name, self.command });
        }
        return null;
    }
};

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

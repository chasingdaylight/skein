//! What each command of the command line takes: the commands and their options.

const std = @import("std");

const Network = @import("../network/Network.zig");
const Project = @import("../Project.zig");
const Approvals = @import("../graph/Approvals.zig");
const Results = @import("../results/Results.zig");
const guard = @import("../serve/guard.zig");

pub const Command = union(enum) {
    help,
    /// `skein CMD --help`: the help of the command named (#412)
    command_help: []const u8,
    version,
    check: Check,
    trace: Trace,
    coverage: Coverage,
    load: Load,
    /// `cost`, which takes what `load` takes
    cost: Load,
    schedule: Schedule,
    /// `migrate plan`
    migrate: Migrate,
    gitlab_requirements: GitlabRequirements,
    jama: GitlabRequirements,
    time: TimeSpent,
    overlay: OverlayCommand,
    apply: Apply,
    journal: Journal,
    mirror: Mirror,
    sync: Sync,
    publish: Publish,
    rewrite_refs: RewriteRefs,
    /// `diff`, and `impact`
    diff: Diff,
    /// `export`
    exporting: Export,
    render: Render,
    serve: Serve,
    /// one of `skein serve`'s editing requests (`skein api`), for the static site's edit mode
    api: Api,
    move: Move,
    new: New,
    link: Link,
    baseline: Baseline,
    pin: Pin,
    examples: Examples,
    template: TemplateCommand,
    init: Init,
    /// the language server
    lsp,
    /// the Model Context Protocol server, on the project at the root given
    mcp: []const u8,
    agents: Agents,
    import: Import,
    review: Review,
    clear: Review,
    approve: Approve,
    result: Result,
    /// `skein completion SHELL`: the script that completes skein's words there
    completion: Shell,
    /// `skein __complete`: the candidates for the last of the words on
    /// standard input, one a line, which the completion scripts ask for
    complete,
    /// the first argument, which names no command
    unknown: []const u8,
    /// what is wrong with the arguments of a command
    misuse: []const u8,
};

/// The shells `skein completion` writes a script for
pub const Shell = enum { bash, zsh, fish, powershell };

/// The options every command that works on a project takes
pub const Common = struct {
    /// where to look for the project from
    root: []const u8 = ".",
    /// which state of the other repositories to read
    state: Network.State = .recorded,
    /// fetch nothing; repositories by url are read from their caches
    offline: bool = false,
    /// files read as given here, not as they are on disk (`skein serve`)
    unsaved: []const Project.Unsaved = &.{},
    /// the baseline the project is read as (an edition of it): its plan takes
    /// the forge's values frozen then, not the forge's now
    baseline: ?[]const u8 = null,
    /// the scenario of the plan read (#481); null for the first
    scenario: ?[]const u8 = null,
};

pub const TemplateCommand = struct {
    common: Common = .{},
    what: What,
    name: ?[]const u8 = null,

    pub const What = enum { list, show, eject, documents };
};

pub const Init = struct {
    /// the directory to start the project in
    root: []const u8 = ".",
    /// the templates it uses; an overlay goes with the template it overlays
    templates: []const []const u8 = &.{},
    /// the templates' options, as `NAME=VALUE`
    options: []const []const u8 = &.{},
};

pub const Check = struct {
    common: Common = .{},
    format: Format = .text,

    pub const Format = enum {
        /// `file:line:column: error: message`, on standard error
        text,
        /// GitHub Actions workflow commands, on standard output
        github,
        /// a GitLab Code Quality report, on standard output
        gitlab,
    };
};

pub const Pin = struct {
    common: Common = .{},
    /// the repository; all of them when null
    name: ?[]const u8 = null,
    /// the commit to record; what the checkout has checked out when null
    revision: ?[]const u8 = null,
};

pub const Trace = struct {
    common: Common = .{},
    id: []const u8,
    json: bool = false,
    /// results files besides the project's own, and what produced them
    results: Results.Given = .{},
};

pub const Coverage = struct {
    common: Common = .{},
    profile: ?[]const u8 = null,
    json: bool = false,
    /// as Markdown, for a job summary or a pull request
    markdown: bool = false,
    /// results files besides the project's own, and what produced them
    results: Results.Given = .{},
    /// where to write GitLab's requirements report
    gitlab_requirements: ?[]const u8 = null,
};

pub const Load = struct {
    common: Common = .{},
    json: bool = false,
};

/// `gitlab-requirements` and `jama`: the items published to another tool
pub const GitlabRequirements = struct {
    common: Common = .{},
    profile: ?[]const u8 = null,
    dry_run: bool = false,
    /// gitlab-requirements: archive the requirements of items outside the profile (#419)
    archive_outside: bool = false,
};

pub const Schedule = struct {
    common: Common = .{},
    /// the day to set as the plan's (`[schedule] as_of`), or today
    as_of: ?[]const u8 = null,
    today: bool = false,
    /// the baseline earned value is reckoned against, in place of `[schedule] baseline` (#462)
    baseline: ?[]const u8 = null,
    /// earned value as JSON, in place of what was scheduled
    json: bool = false,
};

pub const Migrate = struct {
    common: Common = .{},
    what: What = .plan,
    /// do it, rather than say what it would do
    write: bool = false,
    /// the whole plan in plan.tjp, without included files
    single_file: bool = false,

    pub const What = enum { plan };
};

pub const OverlayCommand = struct {
    common: Common = .{},
    /// the issue (`#12`), its field and the value; none of them to list
    issue: ?[]const u8 = null,
    field: ?[]const u8 = null,
    value: ?[]const u8 = null,
    remove: bool = false,
};

pub const Apply = struct {
    common: Common = .{},
    /// say what would be written, and write nothing
    dry_run: bool = false,
    /// write also what changed on both sides
    force: bool = false,
};

pub const Mirror = struct {
    common: Common = .{},
};

/// `journal post|take [TASK...]`
pub const Journal = struct {
    common: Common = .{},
    direction: Direction,
    /// the tasks, by full ID or item ID; none for every one
    tasks: []const []const u8 = &.{},
    /// say what would be written, and write nothing
    dry_run: bool = false,

    /// `post`: entries as comments; `take`: comments as entries
    pub const Direction = enum { post, take };
};

pub const Sync = struct {
    common: Common = .{},
    dry_run: bool = false,
    force: bool = false,
};

pub const Publish = struct {
    common: Common = .{},
    /// the forge to create it on, `kind:owner/repo`
    to: ?[]const u8 = null,
    /// the address of a server other than the public one
    url: ?[]const u8 = null,
    dry_run: bool = false,
};

pub const RewriteRefs = struct {
    common: Common = .{},
    dry_run: bool = false,
};

pub const TimeSpent = struct {
    common: Common = .{},
    /// the work item and the hours; neither for the report
    id: ?[]const u8 = null,
    hours: ?[]const u8 = null,
    by: ?[]const u8 = null,
    on: ?[]const u8 = null,
    note: ?[]const u8 = null,
    json: bool = false,
};

pub const Agents = struct {
    common: Common = .{},
    /// as a skill file, not a section of the instructions
    skill: bool = false,
    /// the file to write, in place of the usual one
    file: ?[]const u8 = null,
};

pub const Diff = struct {
    common: Common = .{},
    /// the commit to compare from (default: HEAD), and the one to compare
    /// to (default: the files as they are)
    revisions: []const []const u8 = &.{},
    /// also what the changes reach
    impact: bool = false,
    json: bool = false,
    markdown: bool = false,
};

pub const Examples = struct {
    common: Common = .{},
    /// the directory the examples go to, from where skein is run
    out: []const u8,
};

pub const Export = struct {
    common: Common = .{},
    what: What = .json,
    profile: ?[]const u8 = null,
    /// the file a workbook goes to, from where skein is run
    out: ?[]const u8 = null,
    /// the baseline of a workbook's earned value, in place of `[schedule] baseline`
    baseline: ?[]const u8 = null,

    pub const What = enum {
        /// everything, as JSON
        json,
        /// as CSV: one row per item, per link, per citation
        items,
        links,
        citations,
        /// as CSV for GitLab's requirements import
        @"gitlab-requirements",
        /// ReqIF 1.2, for DOORS and other requirements tools
        reqif,
        /// a TaskJuggler project file of the plan
        tjp,
        /// the plan as a workbook with live formulas
        xlsx,
    };
};

pub const Baseline = struct {
    common: Common = .{},
    /// the name of the tag; null lists the baselines
    name: ?[]const u8 = null,
    message: ?[]const u8 = null,
};

pub const Link = struct {
    common: Common = .{},
    from: []const u8,
    type_name: []const u8,
    to: []const u8,
};

pub const New = struct {
    common: Common = .{},
    type_name: []const u8,
    /// the ID; for a numbered type, the next free one when null
    id: ?[]const u8 = null,
    /// the source of item files the item goes to
    to: ?[]const u8 = null,
};

pub const Move = struct {
    common: Common = .{},
    /// the ID the item has
    old: []const u8,
    /// the ID it is to have
    new: []const u8,
    /// whether the old ID is kept as an alias; when null, as the project's
    /// `id` says: kept when it has one, since others can then cite it
    alias: ?bool = null,
};

pub const Render = struct {
    common: Common = .{},
    /// the directory the rendered files go to, from where skein is run
    out: []const u8,
    format: Format = .markdown,
    /// only the items of this profile
    profile: ?[]const u8 = null,
    /// results files besides the project's own, and what produced them
    results: Results.Given = .{},
    /// --format document: only the controlled documents, named ID-REVISION
    controlled: bool = false,
    /// each baseline too, under editions/NAME/
    editions: bool = false,
    /// --format html: the edit mode, with skein for WebAssembly from this file
    wasm: ?[]const u8 = null,

    pub const Format = enum {
        /// Markdown for a site generator
        markdown,
        /// the site itself: HTML pages
        html,
        /// each document as one HTML file of its own, for delivery
        document,
    };
};

pub const Serve = struct {
    common: Common = .{},
    port: u16 = default_port,
    /// only the items of this profile
    profile: ?[]const u8 = null,
    /// results files besides the project's own, and what produced them
    results: Results.Given = .{},
    /// the address it listens on: this computer's own by default
    listen: []const u8 = "127.0.0.1",
    /// the address people reach it at, behind a proxy (`https://reqs.example.com`)
    url: ?[]const u8 = null,
    /// how people sign in; none on this computer alone
    sign_in: SignIn = .none,
    /// with `proxy`: the headers that name the signed-in user, and their email
    user_header: []const u8 = "X-Forwarded-User",
    email_header: []const u8 = "X-Forwarded-Email",
    /// with `proxy`: the addresses the proxy connects from (default: this computer)
    proxies: []const []const u8 = &.{},
    /// with `oidc`: the OpenID Connect provider
    issuer: ?[]const u8 = null,
    /// with `forge` and `oidc`: a session ends when not used for this many
    /// hours, and this many days after its sign-in (#303)
    session_hours: u32 = 12,
    session_days: u32 = 7,

    pub const default_port = 8080;

    /// Whether `ip` is this computer's own address
    /// Only the address `serve.local` answers for: another (127.0.0.2, ::1)
    /// would start without a sign-in and then refuse every request
    pub fn loopback(ip: []const u8) bool {
        return std.mem.eql(u8, ip, "127.0.0.1");
    }

    pub const SignIn = enum {
        none,
        /// a reverse proxy signs people in and names them in a header
        proxy,
        /// the project's forge, through OAuth
        forge,
        /// an OpenID Connect provider (`--issuer`)
        oidc,
    };
};

pub const Api = struct {
    common: Common = .{},
    method: Method,
    /// under `/_skein/`, without it: `page`, `source`, `save`
    path: []const u8,
    query: []const u8 = "",

    pub const Method = guard.Method;
};

pub const Import = struct {
    common: Common = .{},
    format: Format = .doorstop,
    /// from the project's root, with forward slashes: the directories of
    /// the Doorstop documents, or the CSV file
    paths: []const []const u8,
    /// csv: the item type of the rows
    item_type: ?[]const u8 = null,
    /// csv: the directory the item files go to
    to: ?[]const u8 = null,
    id_column: ?[]const u8 = null,
    text_column: ?[]const u8 = null,
    replace: bool = false,
    /// doorstop: non-normative items, which nothing links to, as plain
    /// Markdown: headings and introductions, which are narrative
    headings_as_text: bool = false,
    /// doorstop: the attribute whose values are the statuses
    status_from: ?[]const u8 = null,
    /// doorstop: the attribute whose values are the verification methods
    verification_from: ?[]const u8 = null,

    /// jama: the Jama Connect item type to take, by its key (`REQ`)
    jama_type: ?[]const u8 = null,

    pub const Format = enum { doorstop, csv, reqif, @"gitlab-requirements", jama, taskjuggler };
};

pub const Review = struct {
    common: Common = .{},
    ids: []const []const u8 = &.{},
    all: bool = false,
};

pub const Approve = struct {
    common: Common = .{},
    ids: []const []const u8,
    by: ?[]const u8 = null,
    on: ?[]const u8 = null,
    /// the approvals of this merged pull request, in place of `ids`
    from_pull_request: ?u64 = null,
    /// the role the approval is given in, where the type names roles
    as: ?[]const u8 = null,
    /// commit the records, signed with the approver's key
    sign: bool = false,
    /// given in `skein serve`: how the approver was signed in
    signed_in: ?Approvals.SignedIn = null,
};

pub const Result = struct {
    common: Common = .{},
    id: []const u8,
    outcome: Results.Outcome,
    by: ?[]const u8 = null,
    on: ?[]const u8 = null,
    note: ?[]const u8 = null,
    implementation: ?[]const u8 = null,
    /// the files that show it
    evidence: []const []const u8 = &.{},
    /// recorded by an agent (`skein mcp`): `by` says so, whatever it is given (#505)
    agent: bool = false,
};

//! The help text of the command line.

pub const text =
    \\Usage: skein <command> [options]
    \\
    \\Commands:
    \\  check             Check the project: its configuration, schema and items
    \\  trace ID          Show an item with what is above and below it
    \\  coverage          Count the items that are linked to or cited as expected
    \\  diff [REV [REV]]  Show the items added, removed or changed since a commit
    \\  impact [REV]      Show what the changes since a commit reach
    \\  export [WHAT]     Write the graph as JSON, or items, links or citations as CSV,
    \\                    gitlab-requirements: a CSV for GitLab's requirements import,
    \\                    or reqif: ReqIF 1.2, for DOORS and other requirements tools,
    \\                    or tjp: the plan as a TaskJuggler project file,
    \\                    or xlsx --out FILE [--baseline NAME]: the plan as a
    \\                    workbook with formulas, and earned value
    \\  render --out DIR  Write the documents as Markdown for a site generator
    \\  serve [--port N]  Serve the site, rendered as the files change, and edit it
    \\                    there: on this computer, or for a team with --sign-in
    \\  move OLD NEW     Give an item another ID, everywhere the old one is used
    \\  new TYPE [ID]     Start an item: its file, or the marker for a document
    \\  link FROM TYPE TO Add a link of a type from one item to another
    \\  baseline [NAME]   Tag what is committed as a baseline; without NAME, list them
    \\  init [--template NAME]... [--option NAME=VALUE]...
    \\                    Start a project here, from templates' document skeletons
    \\  template list     The templates built into skein
    \\  template show NAME
    \\                    What a template declares, and its options
    \\  template eject NAME
    \\                    Write a template's files into .skein/, to change them
    \\  template documents
    \\                    Write the document skeletons of the templates in use that
    \\                    are not in docs/ yet, those brought along by options too
    \\  examples --out DIR
    \\                    Write the tested examples as files, with an index, for
    \\                    the project's own test driver
    \\  pin [NAME [REV]]  Record the commits of the other repositories that the items
    \\                    are checked against (default: what each has checked out)
    \\  import doorstop DIR...
    \\                    Turn Doorstop documents into skein items, in place
    \\  import csv FILE --type TYPE --to DIR
    \\                    Make an item file in DIR of each row of a CSV file
    \\  import reqif FILE --type TYPE --to DIR
    \\                    Make an item file in DIR of each spec object of a ReqIF file
    \\  import jama PROJECT --jama-type KEY --type TYPE --to DIR
    \\                    Make an item file in DIR of each item of a Jama Connect
    \\                    project, through its REST API
    \\  import taskjuggler FILE [--type TYPE]
    \\                    Take a TaskJuggler project in the project as its plan
    \\                    ([schedule] file), with Skein IDs where its tasks need them
    \\  import taskjuggler FILE --type TYPE --to DIR
    \\                    Make a work item file in DIR of each task of a TaskJuggler
    \\                    project, and .skein/resources.toml of its resources
    \\  import gitlab-requirements FILE
    \\                    Record the GitLab requirement of each item, from the CSV
    \\                    GitLab exports of a project's requirements
    \\  review ID...      Record the links of these items as reviewed
    \\  clear ID...       Record the links to these items as reviewed
    \\  approve ID...     Record an approval of these items as they are now
    \\  result ID pass|fail|skip
    \\                    Record a result a person obtained, such as a procedure
    \\                    carried out by hand, in the results the project keeps
    \\  schedule [--as-of DATE | --today] [--baseline NAME [--json]]
    \\                    Schedule the work items, and write .skein/schedule.toml;
    \\                    a date sets the day the plan is as of ([schedule] as_of);
    \\                    a baseline (a tag or a scenario) gives earned value
    \\  migrate plan [--write] [--single-file]
    \\                    Move the plan from the work items and .skein/resources.toml
    \\                    to TaskJuggler files: say what it would do, or do it
    \\  gitlab-requirements [--profile NAME [--archive-outside]] [--dry-run]
    \\                    Bring the project's GitLab requirements to its items, through
    \\                    GitLab's API: create, update, archive; and keep the map
    \\  jama [--profile NAME] [--dry-run]
    \\                    Bring a Jama Connect project's items to the items, through
    \\                    its REST API (.skein/jama.toml): create, update, relate
    \\  time [ITEM HOURS] Log hours spent on a work item; without them, spent against estimate
    \\  overlay [ISSUE FIELD VALUE]
    \\                    A what-if plan's deviations from the forge: list, record or --remove
    \\  apply             Write the overlay to the forge, and take it out (--dry-run, --force)
    \\  journal post|take [TASK...]
    \\                    The plan's journal and the comments on its tasks' issues: post
    \\                    its entries as comments, or take the mirror's comments as entries
    \\  mirror            Copy the forge's issues, milestones and labels into .skein/mirror/
    \\  sync              Write the overlay to the forge, then refresh the mirror
    \\  publish --to KIND:OWNER/REPO
    \\                    Re-create the mirror on another forge (--url, --dry-run)
    \\  rewrite-refs      Write the new numbers into references to a former forge's issues (--dry-run)
    \\  load              Each person's work, week by week, beside the time they have
    \\  cost              What the plan costs and brings in, per account, month by month
    \\  api GET|POST PATH [QUERY]
    \\                    One of skein serve's editing requests, its body on standard
    \\                    input: how the static site's edit mode asks (render --edit)
    \\  lsp              Serve editors as a language server, on standard input and output
    \\  mcp               Serve AI agents skein's tools (Model Context Protocol), on
    \\                    standard input and output
    \\  agents [--skill]  Write what coding agents should know of Skein into AGENTS.md
    \\                    (or CLAUDE.md, or --file PATH), or as a skill file
    \\  completion SHELL  The script that completes skein's commands, options and
    \\                    item IDs in bash, zsh, fish or powershell
    \\  help              Show this text
    \\  version           Show skein's version
    \\
    \\Options:
    \\  --root DIR        The project, or a directory inside it (default: here);
    \\                    init, import: the directory itself, where the project is
    \\  --json            trace, coverage, diff, impact, load, cost, time: as JSON
    \\  --markdown        coverage, diff, impact: as Markdown, for a pull request
    \\  --profile NAME    coverage, export, render, serve, jama, gitlab-requirements:
    \\                    only the items of this profile
    \\  --current         check, trace, coverage, export, render, serve: read the other
    \\                    repositories at the commit each has checked out, not the
    \\                    one pinned
    \\  --working         the same, with their files as they are, committed or not
    \\  --offline         the same commands, and pin: fetch nothing; a repository
    \\                    by url is read from what its cache holds; schedule, load, cost,
    \\                    baseline: what the forge last said
    \\  --results FILE    trace, coverage, render, serve: test results besides the project's own
    \\                    (TOML, JSON, YAML, JUnit XML or TAP); may be given more
    \\                    than once
    \\  --alias, --no-alias
    \\                    move: keep the old ID as an alias, or not (default: kept
    \\                    when the project declares an id, so others can cite it)
    \\  --all             review, clear: every link, not those of the items named
    \\  --from-pull-request N
    \\                    approve: the approvals merged pull request N had in review,
    \\                    of what it changed
    \\  --template NAME   init: a template the project uses; may be given more than once
    \\  --option NAME=VALUE
    \\                    init: a template's option; may be given more than once
    \\  --dry-run         apply, sync, publish, rewrite-refs, journal, jama, gitlab-requirements:
    \\                    say what would be written, and write nothing
    \\  --archive-outside gitlab-requirements --profile: archive the requirements
    \\                    of items outside the profile too
    \\  --force           apply, sync: write a field that changed on the forge too
    \\  --remove          overlay: give the field back to the forge
    \\  --as-of DATE, --today
    \\                    schedule: schedule as of that day, or today, and keep it in
    \\                    the configuration
    \\  --scenario NAME   trace, load, cost, render, serve: the plan's scenario NAME
    \\                    (TaskJuggler's), not its first
    \\  --write           migrate: do it, rather than say what it would do
    \\  --single-file     migrate plan: the whole plan in plan.tjp, its resources
    \\                    and bookings too
    \\  --skill           agents: write a skill file rather than agent instructions
    \\  --file PATH       agents: the file of agent instructions to write
    \\  --issuer URL      serve --sign-in oidc: the OpenID Connect provider
    \\  --as ROLE         approve: the role the approval is given in, where the type
    \\                    names the roles that must each approve
    \\  --sign            approve: commit the approval, signed with your key (git's
    \\                    user.signingkey: OpenPGP, SSH, or an X.509 certificate)
    \\  --by NAME         approve, result, time: who (default: git's user.name)
    \\  --on DATE         approve, result, time: when, as 2027-03-01 (default: today)
    \\  --note TEXT       result, time: what to keep with it
    \\  --evidence PATH   result: a file that shows it; may be given more than once
    \\  --implementation NAME
    \\                    result: what produced it; trace, coverage, render: what
    \\                    produced the results of --results that name nothing
    \\  --implementation-version VERSION
    \\                    trace, coverage, render: its version
    \\  --gitlab-requirements FILE
    \\                    coverage: also write GitLab's requirements report, for a CI
    \\                    job's artifacts
    \\  --type TYPE       import csv, reqif, jama, taskjuggler: the item type of the rows
    \\  --to DIR          import csv, reqif, jama, taskjuggler: where the item files go
    \\  --id-column NAME, --text-column NAME
    \\                    import csv: the columns of the IDs and the text
    \\                    (default: id, text)
    \\  --replace         import csv, reqif, jama, taskjuggler: write over item files that are there
    \\  --jama-type KEY   import jama: the Jama item type to take (REQ)
    \\  --headings-as-text
    \\                    import doorstop: non-normative items as plain Markdown
    \\  --status-from NAME, --verification-from NAME
    \\                    import doorstop: the attribute that gives the status,
    \\                    or the verification method
    \\  --message TEXT    baseline: what the baseline is, in its tag
    \\  --port N          serve: the port (default 8080)
    \\  --listen ADDR     serve: the address to listen on (default 127.0.0.1); another
    \\                    needs --sign-in and --url
    \\  --url URL         serve: the address people reach it at, behind a proxy
    \\  --sign-in proxy|forge|oidc
    \\                    serve: people sign in through a reverse proxy's header, the
    \\                    project's forge, or an OpenID Connect provider (--issuer
    \\                    URL); the last two with SKEIN_OAUTH_CLIENT_ID and _SECRET
    \\  --user-header NAME, --email-header NAME
    \\                    serve --sign-in proxy: the headers that name the person
    \\                    (default X-Forwarded-User, X-Forwarded-Email)
    \\  --proxy IP        serve --sign-in proxy: an address the proxy connects from
    \\                    (default this computer's); may be given more than once
    \\  --session-hours N, --session-days N
    \\                    serve --sign-in forge|oidc: a session ends when not used
    \\                    for N hours (default 12), and after N days (default 7)
    \\  --out DIR         render, examples: where the files go; export xlsx: the file
    \\  --format NAME     render: markdown for a site generator (the default),
    \\                    html: the site itself, or document: one file per document;
    \\                    check: text (the default), github: annotations for
    \\                    GitHub Actions, or gitlab: a Code Quality report
    \\  --editions        render: each baseline too, under editions/NAME/, with
    \\                    a page that lists them
    \\  --edit --wasm FILE
    \\                    render --format html: pages that edit the files, with skein
    \\                    built for WebAssembly (zig build wasm) running in them
    \\  --controlled      render --format document: only the controlled documents,
    \\                    named ID-REVISION.html, with documents.tsv listing them
    \\
;

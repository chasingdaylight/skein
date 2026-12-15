# Principles

What holds for all of Skein. The reasons are in `docs/swe/design.md`, section 2.

%req[principle.plain-text]
Everything Skein stores about a project shall be in plain text files in the repository of the project: the schema, the items, the review records and the approvals. Skein shall keep no database, and reading those files shall not depend on anything Skein derives from them.

%req[principle.git-only]
Every command that reads the current project shall work with nothing but the files. Skein shall need the `git` program only for what only git has or does: the name of the user; the content of the files at an earlier commit, their history and who last changed them; tags (`baseline.tag`); the other repositories it fetches (`network.fetched`), the commit git records for a submodule (`network.submodules`), and whether the checkout `skein pin` records has changes not committed (`pin.refusals`); the commits, branches, worktrees, merges, pushes and pulls of `skein serve` and `approve --sign` (`serve.save`, `serve.team`); signatures (`approval.signed`); the commit checked out, kept with a result a person recorded (`results.recorded`); the top level of the repository and what it ignores, for the instructions to agents (`agents.todo`); the address of `origin` (`ci.engineering-docs`); and the branch checked out, what git ignores and where the project is in the repository, for the static site's edit mode (`serve.static-edit`).

%req[principle.forge-neutral]
Skein shall reach a forge (GitHub, GitLab, Forgejo) only through an adapter, and no feature of Skein shall depend on something that one of the three lacks. The adapters of all three are built (`forge.gitlab`, `forge.forgejo`), each reading issues, pull requests and their reviews, writing the planning fields back, and taking a published mirror (`forge.publish`; issue #299). GitLab's requirements (`forge.gitlab-requirements`) and Jama Connect (`forge.jama`) are tools of their own that Skein keeps to the items, not features that need them.

%req[principle.schema-driven]
Skein shall have no built-in item type, link type, attribute, category or status. A project declares them, and Skein checks the items of the project against those declarations.

%req[principle.prose-friendly]
It shall be possible to write an item as a paragraph in a document that also contains text that is not an item, so that a specification reads as a document. It shall also be possible to write an item as a file of its own.

%req[principle.compatible]
Since v0.2.2, other projects than Cesium and Skein itself use Skein: a change that existing records, configuration or commands would break needs a way over (a migration, or a warning with the command that mends it) and is marked **Breaking** in the release notes, and the next release then raises the minor version (emanspeaks, 2026-11-29, #336, #343, #344).

%req[principle.deterministic]
The same files shall give the same output, byte for byte. Problems, traces, coverage, exports and the record files Skein writes are in an order that does not depend on the machine, the file system or the run.

%req[principle.one-codebase]
Skein shall build from its own repository alone, into one program with no dependencies at run time. Nothing is fetched during the build, and Skein requires no other tool than `git`. It may use a tool the user has installed for what it does better, such as a forge's own program (`gh`, `glab`) for its sign-in, but does without it when it is not there (emanspeaks, 2026-11-22).

%req[principle.no-silent-mistakes]
Anything Skein cannot read as intended shall be reported, not ignored: an unknown key in a file of `.skein/`, an option that does not belong to a command, a reference to an item that does not exist.

%req[principle.any-input]
Skein is run on repositories it does not control: in CI on pull requests, in editors, and behind `skein serve`. Whatever a file of the repository, a message of an editor or a request to `skein serve` holds, Skein shall read it without stopping or leaking memory: what it cannot read is an error it reports (%[principle.no-silent-mistakes]). Its readers of documents and item files, TOML, TaskJuggler's language, the importers' formats and test results, the language server's messages and `skein serve`'s requests are fuzzed (#494, emanspeaks 2026-12-11; NIST SP 800-218 PW.8).

+++
document = "SW-MAINT"
revision = "A"
item = "PRD-09"
maturity = "B"
+++

# Software maintenance plan

Operations, maintenance and retirement of Skein (%[SWE-075], %[SWE-195], %[SWE-196]), after handbook topic 5.04.

## Process

Skein has no operations of its own: it runs where its users run it. Maintenance is development by the same process (%[SWE-195]): a problem or a change is an issue, analyzed there, made in a pull request with its requirement and its tests, reviewed and released as the [development plan](sdp.md) and the [configuration management plan](scmp.md) say. Fixes go into the next release; there are no patches to earlier ones, which users replace with the next.

A change that would break existing records, configuration or commands (since v0.2.2) needs a way over, a migration or a warning with the command that mends it, and makes the next release a minor one (`principle.compatible`).

**Retirement** (%[SWE-196]): the repository on GitHub is the archive: the code, the documents, every release with its files, and the issues and pull requests. Should Skein be retired, the repository is archived read-only and its releases left in place; this site keeps each release's edition.

## Assurance and risk

Every change passes the [test procedures](test-procedures.md), whatever it is; its risk is weighed in the pull request (a change to a record format, a command's output or the configuration is a risk to existing projects, and says so), and the [risks](risks.md) list what persists.

## Upgrades and delivery

Zig is pinned to an official release and moved to the next one as a change of its own; the extension's npm packages are checked by `npm audit` on every change, and mermaid.js, when it has a newer release, is updated by a pull request into `main` that `.github/workflows/mermaid-updates.yml` opens and that is reviewed and released as any release is, unless `dev` already carries it for the next release. The verification of a change is the same as for any change. Delivery is the release: users install it from GitHub, the Visual Studio Marketplace or Open VSX, and the extension updates itself. Skein's license is in `LICENSE`; it needs no operational backups, since everything it keeps is in the projects' repositories.

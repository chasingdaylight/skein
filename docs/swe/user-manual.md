+++
document = "SW-SUM"
revision = "A"
item = "PRD-20"
maturity = "B"
+++

# Software user manual

How to use Skein (%[SWE-077]), after handbook topic 5.12. The manual is the documentation of this site: this page says where each of the handbook's topics is.

## Summary

What Skein is for, what it needs and how it works: the [overview](../index.md). It needs `git` and nothing else installed; it keeps no data outside the project's files, and signs people in only for `skein serve` for a team ([the web interface](../web.md)). Help and problems: the repository's issues on GitHub.

## Access

Getting Skein and a first project: the [quickstart](../quickstart.md). Learning by doing: the tutorials, for [a project under NPR 7150.2D](../tutorial-npr7150.md), [existing code](../tutorial-existing-code.md) and [planning](../tutorial-planning.md), and the [examples](../examples.md). In an editor: [VS Code](../vscode.md).

## Reference

- Writing a project: [writing items](../writing-items.md), [project files](../project-files.md), [templates](../templates.md).
- Every command, its options, its messages and its exit status: [commands](../commands.md), and `skein CMD --help`.
- Working with others: [reviewing and approvals](../reviewing.md), [the web interface](../web.md), [the forge](../forge.md), [other repositories](../repositories.md).
- Results and data from other tools: [test results](../results.md), [importing](../importing.md).

Recovery from errors: Skein writes only files of the project, through git, so any change it makes can be seen with `git diff` and undone with git; a command that cannot do what it was asked says why and changes nothing.

## Limitations and safety

Skein is not safety-critical and controls nothing outside the project's files. A project that relies on what it reports for safety-critical work accredits it as a tool ([safety-critical software determination](safety-criticality.md)). What Skein does not do yet is in [what is to come](requirements/planned.md).

## This version

What is new or changed in each version: its [release notes](https://github.com/chasingdaylight/skein/releases), and for the VS Code extension its changelog. Each earlier release's documentation is on this site too, as its own edition.

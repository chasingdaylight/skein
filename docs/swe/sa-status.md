+++
document = "SA-STATUS"
revision = "A"
+++

# Software assurance status report

The status of Skein's assurance (handbook topic 5.19), kept current on this page rather than written per period: the counts below are generated each time the page is rendered.

## Status

Skein is in development and in use: each release is an increment, and the next is gathered on `dev`. The open work, its order and whose action is next are in the [Skein Roadmap](https://github.com/orgs/chasingdaylight/projects/1); the state of the release under way is its pull request from `dev` to `main`, whose CI run is the latest check of the whole.

## Work done and planned

The [analyses](sa-analyses.md) run on every change; the review of a release is its pull request into `main`. The work planned for assurance is in the Roadmap's issues, as all other work is.

## Findings

Issues and non-conformances found are GitHub issues ([problem reports](problem-reports.md)); findings of the analyses not in an issue are listed with them.

## Metrics

What `skein coverage` counts: the traces of the requirements, the design and the code, and the rows the mapping matrices still need.

```skein
coverage
```

## Watch items

The assurance of Skein is not independent of its development ([assurance plan](sap.md)); a project that relies on Skein for its own assurance accounts for that when it accredits Skein as a tool.

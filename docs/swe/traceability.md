+++
document = "SW-RTM"
revision = "A"
item = "PRD-12"
maturity = "B"
+++

# Bidirectional traceability

The traces of %[SWE-052] that class C requires, each kept by links or citations and shown both ways: `skein trace ID` gives an item with everything above and below it, and `skein coverage` counts the gaps.

## Higher-level requirements to software requirements

None: Skein is part of no system, and its requirements have no higher-level requirements above them ([requirements](srs.md), "Higher-level requirements").

## Software requirements to hazards

None: Skein has no [hazards](hazards.md).

## Software requirements to design

Each requirement is satisfied by one component of the [design](design.md), by a `satisfies` link from the component. Skein's project declares the link type itself (`.skein/links/satisfies.toml`), in place of the template's: the template's links to numbered software requirements (`SRS-001`), and Skein's requirements are the type `req`, with IDs that say what they are about.

```skein
matrix satisfies
```

## Design to code

Each component is cited by its main source files, `// implements: DES-005` before their imports: the citation set `code` of `.skein/config.toml`, which `skein coverage` expects of every component. `skein trace DES-005` lists the files; the component's text names the directories it is made of.

## Software requirements to verification

Each implemented requirement is cited by the tests that check it (`// req:` before a test file's imports), the citation set `test`; the [test procedures](test-procedures.md) run them all. Those without a test are listed below; the [assurance analyses](sa-analyses.md) say how they are verified instead.

```skein
coverage profile=implemented
```

## Software requirements to non-conformances

Non-conformances are GitHub issues ([problem reports](problem-reports.md)), each naming the requirements it is against. Skein reads them from the forge: `skein trace ID` lists the bugs against a requirement, `skein coverage` counts the requirements with open ones, and the pull request that mends one changes or adds the test that cites the requirement, so the trace leads on to the fix.

```skein
bugs
```

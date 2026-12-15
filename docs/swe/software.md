# Skein's software documents

Skein documents itself as software under NASA's NPR 7150.2D, class C, not safety-critical, with its own `npr7150.2d` template (emanspeaks, 2026-12-05; #379). These pages are the products the NPR asks of such a project, as the NASA Software Engineering Handbook reads it: a worked example of a project that uses Skein, built from the template's skeletons and kept with the code. The NPR's requirements and the handbook's reading of each are Skein's own, provided read-only from its template at `standards/` (not on disk); a reference such as %[SWE-013] leads to them.

Where to start: the [development plan](sdp.md) says how Skein is made and where each part of the work is recorded; the [requirements](srs.md) say what it does, the [design](design.md) how, the [traceability](traceability.md) page ties them to the code and the tests, and the [Requirements Mapping Matrix](rmm.md) says how each requirement of the NPR is met, with the deviations asked for it.

```skein
documents
```

The rest of the documentation, from the [overview](../index.md) on, is the [user manual](user-manual.md).

## Combined and left out

A project of one maintainer keeps few documents (handbook topic 7.18). The [development plan](sdp.md) holds the life cycle, the reviews and the training; the [configuration management plan](scmp.md) the release process; the [assurance plan](sap.md) the assurance of a project without an assurance organization of its own. The documents of safety and of IV&V say why they have nothing more to say: Skein has no safety-critical software and no IV&V.

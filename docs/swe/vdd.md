+++
document = "SW-VDD"
revision = "A"
item = "PRD-19"
maturity = "B"
+++

# Version description

What a release of Skein is (%[SWE-063]), after handbook topic 5.16. Each release's version description is its [GitHub release](https://github.com/chasingdaylight/skein/releases), which CI writes; this page says what each holds and where.

## Identification

The release is named by its version and tagged `vX.Y.Z` on the commit it was built from ([configuration management](scmp.md)). `skein version` prints the version of a program; the VS Code extension's packages carry the same version.

## Contents

- `skein` for Linux, macOS and Windows on x86-64 and ARM64 (archives), and for WebAssembly (`wasm32-wasi`);
- the VS Code extension: one package per platform, with that platform's `skein`, and a universal one without it; also published to the Visual Studio Marketplace and Open VSX;
- the GitHub Action, `chasingdaylight/skein` at the tag, listed in the GitHub Marketplace;
- its software bill of materials, `skein-vVERSION.spdx.json` (SPDX 2.3): the program, Zig's standard library and mermaid.js, and the extension with its npm packages, each with its version and license;
- `SHA256SUMS` of the files; and, when the release's signing is turned on, a detached GPG signature of it (the key is `SIGNING-KEY.asc` in the repository) and build attestations.

The life-cycle data that defines a release is the repository at its tag: these documents, the requirements, the tests and their CI run.

## Building

`zig build` with the pinned Zig release (`minimum_zig_version` in `build.zig.zon`), from the repository at the tag; nothing is fetched. CI's job "Compile" builds every platform's program, and the jobs "Sign skein.exe" and "Sign and notarize the macOS skein" sign them. `SHA256SUMS`, the signature and the attestations show that a file is the one CI built.

## Changes

The release's notes, generated from the titles and labels of its pull requests (`.github/release.yml`): fixes, features, performance, tests, internal changes, CI and packaging, and the rest; a breaking change is marked **Breaking**. The VS Code extension's changes are also in its changelog (`editors/vscode/CHANGELOG.md`). The issues still open, with any workaround, are the repository's issues.

## Checks

The release passed every test procedure ([test report](test-report.md)). It was checked against the [coding standard](coding-standard.md) by its analyzers in CI, with no finding left (%[SWE-135], %[SWE-185]), and the extension's dependencies by `npm audit`.

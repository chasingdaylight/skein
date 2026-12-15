# Releases

What each release carries beside Skein's program and its VS Code extension. How a release is made is in the [configuration management plan](../scmp.md); what it holds, in the [version description](../vdd.md).

%req[release.sbom]
Each release shall carry a software bill of materials, `skein-vVERSION.spdx.json`, in SPDX 2.3: Skein's program with Zig's standard library and mermaid.js, and the VS Code extension with the npm packages it installs for production, each with its version, license, origin and, where its source gives one, its checksum. It is made by CI's release job from the files that pin the components (`build.zig.zon`, `vendor/mermaid/VERSION`, the extension's lock file), and summed and attested with the other files of the release. It is refused, and so the release, when a component that ships has no row in the components table of the [development plan](../sdp.md) or a row names none: the tests check the repository's own (#493, emanspeaks 2026-12-11; NIST SP 800-218 PS.3.2).

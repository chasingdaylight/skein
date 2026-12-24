const std = @import("std");

pub const zon = @import("../build.zig.zon");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const options = b.addOptions();
    options.addOption([]const u8, "version", zon.version);
    // for the tests that check the example projects, and the list of templates
    options.addOptionPathUntracked("examples_dir", b.path("examples"));
    options.addOptionPathUntracked("templates_dir", b.path("templates"));
    // for the test that the VS Code extension's TaskJuggler grammar is the one written
    // for the test that the release's SBOM matches the components table (#493)
    options.addOptionPathUntracked("root_dir", b.path("."));
    options.addOptionPathUntracked("textmate_grammar", b.path("editors/vscode/syntaxes/taskjuggler.tmLanguage.json"));

    // the templates, built into the program
    const templates = b.createModule(.{ .root_source_file = b.path("templates/__root__.zig") });

    const mod = skein(b, target, optimize, options, templates);

    const exe = b.addExecutable(.{
        .name = "skein",
        .root_module = mod,
    });
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();
    const run_step = b.step("run", "Run skein");
    run_step.dependOn(&run_cmd.step);

    // skein built for WebAssembly, for the static site's edit mode (`render --edit`)
    const wasm = b.addExecutable(.{
        .name = "skein",
        .root_module = skein(b, b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .wasi }), .small, options, templates),
    });
    const install_wasm = b.addInstallArtifact(wasm, .{ .dest_dir = .{ .override = .{ .custom = "web" } } });
    b.step("wasm", "Build skein for WebAssembly, for render --edit: zig-out/web/skein.wasm").dependOn(&install_wasm.step);

    // code coverage (#466): kcov runs the installed test binary, built by LLVM
    const kcov = b.option(bool, "kcov", "Install the tests as zig-out/bin/skein-test, for kcov") orelse false;
    const tests = b.addTest(.{ .name = "skein-test", .root_module = mod, .use_llvm = if (kcov) true else null });
    if (kcov) b.installArtifact(tests);
    const test_step = b.step("test", "Run skein's unit tests");
    const run_tests = b.addRunArtifact(tests);
    // some of the tests read the repository itself (its requirements, `.skein/`,
    // every `// req:` comment, the examples and the templates), none of which
    // are inputs of the step: a cached pass would hide a change that breaks them
    run_tests.has_side_effects = true;
    test_step.dependOn(&run_tests.step);

    // the fuzz tests alone (#494), for `zig build fuzz --fuzz[=N]`; `test` runs their corpora
    const fuzz_tests = b.addTest(.{ .name = "skein-fuzz", .root_module = mod, .filters = &.{"fuzz:"}, .use_llvm = true });
    const run_fuzz = b.addRunArtifact(fuzz_tests);
    run_fuzz.has_side_effects = true;
    b.step("fuzz", "Run the fuzz tests: --fuzz feeds them the fuzzer's inputs").dependOn(&run_fuzz.step);

    // the generator of the npr7150.2d template's requirements, run by hand
    // when NASA revises the NPR; not part of the skein program
    const npr = b.createModule(.{
        .root_source_file = b.path("tools/npr7150/__main__.zig"),
        .target = target,
        .optimize = optimize,
    });
    // skein's own code, shared rather than copied
    npr.addImport("skein", mod);
    const npr_run = b.addRunArtifact(b.addExecutable(.{ .name = "npr7150", .root_module = npr }));
    npr_run.addPassthruArgs();
    b.step("npr7150", "Write NPR 7150.2D as skein documents: -- HTML_DIR OUT_DIR RETRIEVED").dependOn(&npr_run.step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = npr })).step);

    // the TextMate grammar of TaskJuggler's language, written into the VS Code
    // extension from Skein's keyword tables when they change (#480)
    const textmate = b.createModule(.{
        .root_source_file = b.path("tools/textmate/__main__.zig"),
        .target = target,
        .optimize = optimize,
    });
    textmate.addImport("skein", mod);
    const textmate_run = b.addRunArtifact(b.addExecutable(.{ .name = "textmate", .root_module = textmate }));
    textmate_run.setCwd(b.path("."));
    b.step("textmate", "Write the VS Code extension's TaskJuggler grammar from Skein's keywords").dependOn(&textmate_run.step);

    // the release's software bill of materials, written by CI's release job (#493)
    const sbom = b.createModule(.{
        .root_source_file = b.path("tools/sbom/__main__.zig"),
        .target = target,
        .optimize = optimize,
    });
    sbom.addOptions("build_options", options);
    const sbom_run = b.addRunArtifact(b.addExecutable(.{ .name = "sbom", .root_module = sbom }));
    sbom_run.setCwd(b.path("."));
    sbom_run.addPassthruArgs();
    b.step("sbom", "Write the release's SBOM: -- OUT.spdx.json COMMIT CREATED").dependOn(&sbom_run.step);
    const sbom_tests = b.addRunArtifact(b.addTest(.{ .root_module = sbom }));
    // it reads the repository's files, which are not inputs of the step
    sbom_tests.has_side_effects = true;
    test_step.dependOn(&sbom_tests.step);

    // the text of a PDF, for the generators of templates from standards published as PDF
    const pdf = b.createModule(.{
        .root_source_file = b.path("tools/pdf/__main__.zig"),
        .target = target,
        .optimize = optimize,
    });
    const pdf_run = b.addRunArtifact(b.addExecutable(.{ .name = "pdftext", .root_module = pdf }));
    pdf_run.addPassthruArgs();
    b.step("pdftext", "Write the text of a PDF: -- FILE.pdf OUT.txt").dependOn(&pdf_run.step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = pdf })).step);

    // the time of check and coverage on a large project, against its limit (#449)
    const bench = b.createModule(.{
        .root_source_file = b.path("tools/bench/__main__.zig"),
        .target = target,
        .optimize = optimize,
    });
    const bench_run = b.addRunArtifact(b.addExecutable(.{ .name = "bench", .root_module = bench }));
    bench_run.addPassthruArgs();
    // the project it times is not an input of the step
    bench_run.has_side_effects = true;
    b.step("bench", "Time check and coverage on a large project: -- SKEIN DIR [SECONDS]").dependOn(&bench_run.step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = bench })).step);

    // the rules of the coding standard that the compiler and the analyzers leave
    const codestyle = b.createModule(.{
        .root_source_file = b.path("tools/codestyle/__main__.zig"),
        .target = target,
        .optimize = optimize,
    });
    codestyle.addImport("skein", mod);
    const codestyle_run = b.addRunArtifact(b.addExecutable(.{ .name = "codestyle", .root_module = codestyle }));
    codestyle_run.addPassthruArgs();
    b.step("codestyle", "Check Zig files against the coding standard: -- PATH...").dependOn(&codestyle_run.step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = codestyle })).step);
}

/// The skein program's module, for `target`
fn skein(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, options: *std.Build.Step.Options, templates: *std.Build.Module) *std.Build.Module {
    const mod = b.createModule(.{
        .root_source_file = b.path("src/__root__.zig"),
        .target = target,
        .optimize = optimize,
    });
    mod.addOptions("build_options", options);
    mod.addImport("templates", templates);
    // code of other projects built into skein: mermaid.js
    mod.addImport("vendor", b.createModule(.{ .root_source_file = b.path("vendor/__root__.zig") }));
    return mod;
}

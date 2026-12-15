// Plain Node.js tests of how the extension shows the standards Skein
// provides (#495): a content provider for their scheme, which asks the
// language server for their text, and the scheme among the client's.

// req: templates.standards-provided
import * as assert from "node:assert/strict";
import * as fs from "node:fs";
import * as path from "node:path";
import { test } from "node:test";

const root = path.join(__dirname, "..", "..");
const read = (file: string) => fs.readFileSync(path.join(root, file), "utf8");

test("the standards' scheme is the server's, and its text comes from the server", () => {
  const standards = read("src/standards.ts");
  const server = read("../../src/lsp/standard_uri.zig");
  assert.ok(standards.includes('export const standardScheme = "skein-standard";'));
  assert.ok(server.includes('pub const scheme = "skein-standard";'));
  assert.ok(standards.includes("registerTextDocumentContentProvider(standardScheme, provider)"));
  assert.ok(standards.includes('"skein/standardText", { uri: uri.toString() }'));
  assert.ok(read("src/extension.ts").includes("registerStandards(context, server);"));
});

test("the language client serves the standards' documents too", () => {
  assert.ok(read("src/client.ts").includes('documentSelector: [{ scheme: "file" }, { scheme: standardScheme }]'));
});

// The standards Skein provides (#495): they are not on disk, so the server
// gives their files `skein-standard` URIs (src/lsp/standard_uri.zig), and
// this provider asks it for their text, which VS Code shows read-only.

import * as vscode from "vscode";
import type { Server } from "./client";

export const standardScheme = "skein-standard";

export function registerStandards(context: vscode.ExtensionContext, server: Server): void {
  const changed = new vscode.EventEmitter<vscode.Uri>();
  const provider: vscode.TextDocumentContentProvider = {
    onDidChange: changed.event,
    async provideTextDocumentContent(uri: vscode.Uri): Promise<string> {
      const text = await server.quietly<string | null>("skein/standardText", { uri: uri.toString() });
      return text ?? `Skein has no standard at ${uri.path}, or its language server is not running.\n`;
    },
  };
  context.subscriptions.push(
    changed,
    vscode.workspace.registerTextDocumentContentProvider(standardScheme, provider),
    // once the server has started again, the standards open are read again
    server.onDidChange(() => {
      for (const d of vscode.workspace.textDocuments) if (d.uri.scheme === standardScheme) changed.fire(d.uri);
    }),
  );
}

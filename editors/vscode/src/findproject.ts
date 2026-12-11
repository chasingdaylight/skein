// Whether the workspace has a skein project: the language server starts
// only where it has one (vscode.server).

import * as vscode from "vscode";

/** Whether a folder of the workspace is in a skein project, or has one inside it */
export async function hasProject(): Promise<boolean> {
  for (const folder of vscode.workspace.workspaceFolders ?? []) {
    if (folder.uri.scheme !== "file") continue;
    for (let dir = folder.uri; ; ) {
      if (await exists(vscode.Uri.joinPath(dir, ".skein", "config.toml"))) return true;
      const parent = vscode.Uri.joinPath(dir, "..");
      if (parent.path === dir.path) break;
      dir = parent;
    }
  }
  const inside = await vscode.workspace.findFiles("**/.skein/config.toml", "**/{node_modules,zig-out,zig-pkg}/**", 1);
  return inside.length > 0;
}

async function exists(uri: vscode.Uri): Promise<boolean> {
  try {
    await vscode.workspace.fs.stat(uri);
    return true;
  } catch {
    return false;
  }
}

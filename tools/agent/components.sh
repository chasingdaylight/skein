#!/usr/bin/env bash
# components.sh: the defect watch of the components Skein ships (SWE-203;
# docs/swe/sdp.md, "Components"), as a Markdown checklist for the release
# review: the advisories that name the versions pinned, and the newer
# releases, whose notes the reviewer reads for fixes that reach Skein.
# Run from the repository root.
set -uo pipefail
export GH_TOKEN="${GH_TOKEN:-$(bash /c/scratch/github-apps/app-token.sh chasingdaylight)}"

# item OK TEXT: one line of the checklist
item() { if [ "$1" = 0 ]; then echo "- [x] $2"; else echo "- [ ] $2"; fi; }

# advisories PACKAGE@VERSION: the GitHub advisories (npm) that affect it
advisories() {
  gh api "advisories?ecosystem=npm&affects=$1&per_page=100" --jq '[.[] | "\(.ghsa_id) (\(.severity))"] | join(", ")'
}

echo "### Components"
echo

v=$(cat vendor/mermaid/VERSION)
out=$(advisories "mermaid@$v")
[ -z "$out" ] && ok=0 || ok=1
item $ok "mermaid.js $v: advisories ${out:-none}"
latest=$(npm view mermaid version 2> /dev/null)
[ "$latest" = "$v" ] && ok=0 || ok=1
item $ok "mermaid.js: newest release ${latest:-unknown}; a newer one comes by the mermaid-updates pull request, checked by \`tools/mermaid/check.sh\`"

v=$(sed -nE 's/.*"vscode-languageclient": "([^"]+)".*/\1/p' editors/vscode/package.json)
out=$(advisories "vscode-languageclient@$v")
[ -z "$out" ] && ok=0 || ok=1
item $ok "vscode-languageclient $v: advisories ${out:-none}"
out=$(cd editors/vscode && npm audit --omit=dev 2>&1 | tail -1)
case "$out" in *"found 0 vulnerabilities"*) ok=0 ;; *) ok=1 ;; esac
item $ok "The extension's packages, \`npm audit --omit=dev\`: $out"
latest=$(npm view vscode-languageclient version 2> /dev/null)
[ "$latest" = "$v" ] && ok=0 || ok=1
item $ok "vscode-languageclient: newest release ${latest:-unknown}"

v=$(sed -nE 's/.*minimum_zig_version = "([^"]+)".*/\1/p' build.zig.zon)
latest=$(curl -fsS https://ziglang.org/download/index.json | grep -oE '"[0-9]+\.[0-9]+\.[0-9]+": ?\{' | head -1 | tr -dc '0-9.')
[ "$latest" = "$v" ] && ok=0 || ok=1
item $ok "Zig's standard library $v: newest release ${latest:-unknown}; Zig publishes no advisories, so a newer release's notes are read for fixes to the parts of std Skein uses"

v=$(sed -nE 's/.*zine\?ref=v([0-9.]+)#.*/\1/p' site/build.zig.zon)
latest=$(gh api repos/kristoff-it/zine/tags --jq '.[0].name' 2> /dev/null)
[ "$latest" = "v$v" ] && ok=0 || ok=1
item $ok "Zine $v (the site only): newest tag ${latest:-unknown}"

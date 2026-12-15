#!/usr/bin/env bash
# audit.sh: the evidence of a release's configuration audits
# (docs/swe/scmp.md, "Audits"), as a Markdown checklist for the release's
# pull request; the auditor adds what only reading can check.
#   audit.sh fca          the functional audit, on dev before the release
#   audit.sh pca VERSION  the physical audit, once CI has released VERSION
# Run from the repository root; SKEIN names the program (zig-out/bin/skein).
# cspell:ignore Rollup
set -uo pipefail
export GH_TOKEN="${GH_TOKEN:-$(bash /c/scratch/github-apps/app-token.sh chasingdaylight)}"
repo=chasingdaylight/skein
skein="${SKEIN:-zig-out/bin/skein}"

# item OK TEXT: one line of the checklist
item() { if [ "$1" = 0 ]; then echo "- [x] $2"; else echo "- [ ] $2"; fi; }

fca() {
  local version prev out ok
  version=$(bash .github/workflows/version.sh) || { echo "version.sh: the places disagree"; return 1; }
  prev=$(git describe --tags --abbrev=0 origin/main)
  echo "### Functional configuration audit of v$version"
  echo
  out=$("$skein" check 2>&1 | tail -1)
  case "$out" in *"no problems"*) ok=0 ;; *) ok=1 ;; esac
  item $ok "\`skein check\`: $out"
  out=$("$skein" coverage --profile implemented 2>&1 | grep -E "^(satisfies links to req|test citations of req)")
  item 0 "Traceability of the implemented requirements: $(echo "$out" | paste -sd ';' | sed 's/;/; /')"
  out=$(gh pr list --repo $repo --base main --head dev --state open --json number,statusCheckRollup \
    --jq '.[0] | "#\(.number): \([.statusCheckRollup[] | select((.conclusion // .state) as $c | ["SUCCESS","SKIPPED","NEUTRAL"] | index($c) | not)] | length) checks not passed or still running"')
  case "$out" in *": 0 checks"*) ok=0 ;; *) ok=1 ;; esac
  item $ok "Every test on every platform, the standing pull request's CI: $out"
  out=$(gh api "repos/$repo/milestones?state=all" --jq ".[] | select(.title == \"v$version\") | .open_issues")
  [ "$out" = 0 ] && ok=0 || ok=1
  item $ok "Every change of the milestone v$version done or moved: ${out:-no milestone} open"
  out=$(gh issue list --repo $repo --label bug --state all --milestone "v$version" --limit 500 --json number,labels \
    --jq '[.[] | select([.labels[].name | startswith("severity: ")] | any | not) | "#\(.number)"] | join(", ")')
  [ -z "$out" ] && ok=0 || ok=1
  item $ok "Every bug of the milestone has its severity label (docs/swe/problem-reports.md): ${out:-all have}"
  out=$(gh issue list --repo $repo --label bug --state all --milestone "v$version" --limit 500 --json number,body \
    --jq '[.[] | select(.body | test("(?im)^[\\s>*-]*\\**requirements?\\**:|^#+\\s*requirements?\\s*$") | not) | "#\(.number)"] | join(", ")')
  [ -z "$out" ] && ok=0 || ok=1
  item $ok "Every bug of the milestone names the requirements it is against, or none (\`skein trace\`): ${out:-all do}"
  out=$("$skein" diff "$prev" HEAD 2>&1 | sed -nE 's/^(Added|Changed|Removed) \(([0-9]+)\):$/\1 \2/p' | paste -sd ',' | sed 's/,/, /g')
  item 0 "Items changed since $prev (\`skein diff $prev\`, each by a pull request of the release): ${out:-none}"
}

pca() {
  local version="$1" tag="v$1" sha out ok bad sums
  echo "### Physical configuration audit of $tag"
  echo
  sha=$(git rev-parse "$tag^{commit}" 2>/dev/null) || { item 1 "The tag $tag exists"; return 1; }
  out=$(git show "$tag:build.zig.zon" | sed -nE 's/^    \.version = "([^"]+)",$/\1/p')
  [ "$out" = "$version" ] && ok=0 || ok=1
  item $ok "The tag $tag is on ${sha:0:12}, whose build.zig.zon states $out"
  out=$(gh run list --repo $repo --commit "$sha" --workflow ci.yml --json conclusion --jq '[.[].conclusion] | join(", ")')
  case "$out" in success*) ok=0 ;; *) ok=1 ;; esac
  item $ok "CI that built and released it: $out"
  sums=$(gh release download "$tag" --repo $repo --pattern SHA256SUMS --output - 2>/dev/null)
  bad=0
  while read -r name digest; do
    [ "$name" = SHA256SUMS ] || [ "$name" = SHA256SUMS.asc ] && continue
    if ! grep -q "^${digest#sha256:}  $name\$" <<<"$sums"; then echo "  - $name: not as SHA256SUMS says"; bad=1; fi
    if [ "$(gh api "repos/$repo/attestations/$digest" --jq '.attestations | length' 2>/dev/null)" = 0 ]; then echo "  - $name: no attestation"; bad=1; fi
  done < <(gh api "repos/$repo/releases/tags/$tag" --jq '.assets[] | "\(.name) \(.digest)"')
  item $bad "Every file of the release is in SHA256SUMS, with GitHub's digest, and attested"
  out=$(gh release download "$tag" --repo $repo --pattern "skein-$tag-test-report.md" --output - 2>/dev/null | grep -c '^## ')
  [ "${out:-0}" -ge 7 ] && ok=0 || ok=1
  item $ok "The test report is with the release (docs/swe/test-report.md): ${out:-0} jobs recorded"
  out=$(gh release download "$tag" --repo $repo --pattern "skein-$tag.spdx.json" --output - 2>/dev/null | grep -cE '"spdxVersion": "SPDX-2.3"|"name": "(skein|chasingdaylight.skein)"')
  [ "${out:-0}" -ge 3 ] && ok=0 || ok=1
  item $ok "The software bill of materials is with the release, in SPDX 2.3, naming the program and the extension (release.sbom)"
  out=$(git grep -nwE "TBD|TBR" "$tag" -- docs/swe/requirements docs/requirements | wc -l)
  [ "$out" = 0 ] && ok=0 || ok=1
  item $ok "No TBD or TBR in the requirements at $tag: $out"
  out=$(gh release view "$tag" --repo $repo --json body --jq '.body | length')
  [ "${out:-0}" -gt 0 ] && ok=0 || ok=1
  item $ok "The version description (the release's notes) is written"
}

case "${1:-}" in
  fca) fca ;;
  pca) [ -n "${2:-}" ] || { echo "usage: audit.sh pca VERSION"; exit 2; }; pca "$2" ;;
  *) echo "usage: audit.sh fca | audit.sh pca VERSION"; exit 2 ;;
esac

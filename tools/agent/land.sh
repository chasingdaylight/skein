#!/usr/bin/env bash
# land.sh --model "Claude MODEL" ISSUE LABEL "COMMIT" "PR TITLE" BODY_FILE close|keep PATH...
# Lands a change of an agent's on dev: the checks, a commit of the PATHs
# named (never everything: emanspeaks works in this tree too) on the current
# branch (not dev or main), a pull request into dev with the label, its
# merge, and the issue closed (close) or commented on (keep); ISSUE - for a
# change emanspeaks asked for without one. The model is
# the one the agent runs on, for the commit's Co-Authored-By. Run from a
# branch made for the change; the app's wrappers are outside the repository
# (see CLAUDE.md).
set -euo pipefail
[ "${1:-}" = --model ] && [ -n "${2:-}" ] || { echo "land.sh: first --model \"Claude MODEL\", the model this agent runs on (Claude Opus 5.5, say)"; exit 1; }
model=$2
shift 2
issue=$1 label=$2 message=$3 title=$4 body=$5 close=$6
shift 6
body="$(cd "$(dirname "$body")" && pwd)/$(basename "$body")"
cd "$(dirname "$0")/../.."
export GH_TOKEN="$(bash /c/scratch/github-apps/app-token.sh chasingdaylight)"
Z=${ZIG:-zig}
branch=$(git branch --show-current)
[ "$branch" != dev ] && [ "$branch" != main ] || { echo "land.sh: on $branch; make a branch for the change first"; exit 1; }
# the label is needed after the push: a wrong one is refused before anything is done
gh label list --limit 100 --json name -q '.[].name' < /dev/null | grep -qx -- "$label" || { echo "land.sh: the repository has no label '$label'"; exit 1; }

# every place that states the version agrees, as CI checks
bash .github/workflows/version.sh > /dev/null
# the linters at the versions pinned for land.sh and CI alike
source .github/workflows/linters.sh
"$Z" fmt --check build build.zig src templates tools site/gen site/build.zig
"$Z" build
"$Z" build test
"$Z" build codestyle -- src tools build site/gen | tail -1
./zig-out/bin/skein check
npx --no-install "markdownlint-cli2@$MARKDOWNLINT_CLI2_VERSION" "**/*.md" 2>&1 | tail -1
npx --no-install "cspell@$CSPELL_VERSION" --no-progress "**/*.md" ".github/**" "src/**" "build/**" "templates/**" "tools/**" "site/gen/**" "site/build.zig" "site/assets/editions.js" "site/assets/explorer.js" "site/assets/skein.js" "site/assets/theme.js" "site/layouts/**" "editors/vscode/src/**" "editors/vscode/test/**" 2>&1 | tail -1
# the VS Code extension's checks, when it is among what lands
for path in "$@"; do
  case "$path" in
    editors/vscode/*)
      (cd editors/vscode && npm ci --no-fund --no-audit > /dev/null && npm audit && npm run -s typecheck && npm run -s unit 2>&1 | grep -E '^# (pass|fail)' && npm run -s build)
      break ;;
  esac
done

# .claude/ may be in the checkout's own ignore file: its paths are added past it
for path in "$@"; do
  case "$path" in
    .claude/*) git add -f -- "$path" ;;
    *) git add -- "$path" ;;
  esac
done
git status --short
bash /c/scratch/github-apps/app-git.sh chasingdaylight commit -q -m "$message" -m "Co-Authored-By: $model <noreply@anthropic.com>"
bash /c/scratch/github-apps/app-git.sh chasingdaylight push -q -u origin "$branch" 2>&1 | tail -1 || true
url=$(gh pr create --base dev --head "$branch" --title "$title" --body-file "$body" --label "$label" < /dev/null | tail -1)
echo "$url"
gh pr merge "$url" --merge < /dev/null 2>&1 | tail -1
git switch -q dev
bash /c/scratch/github-apps/app-git.sh chasingdaylight pull -q --ff-only
git branch -D "$branch" | tail -1
git fetch -q --prune
if [ "$issue" = - ]; then
  : # a change with no issue
elif [ "$close" = close ]; then
  gh issue close "$issue" --comment "Landed on dev with #${url##*/}. _Posted by Claude at the request of emanspeaks._" < /dev/null | tail -1
else
  gh issue comment "$issue" --body "Part of this landed on dev with #${url##*/}. _Posted by Claude at the request of emanspeaks._" < /dev/null | tail -1
fi
git log --oneline -1

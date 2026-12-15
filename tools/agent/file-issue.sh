#!/usr/bin/env bash
# file-issue.sh [--bug LEVEL] TITLE BODY_FILE MILESTONE AFTER_NUMBER [BLOCKER...]
# Files a skein issue as the app, with the labels feature and agent (with
# --bug, bug and its severity, "severity: 3" or "severity: 4", from
# docs/swe/problem-reports.md, instead of feature; the body must name the
# requirements the bug is against, "Requirements: ID, ..." or "none"), puts it
# in the Roadmap after the row of AFTER_NUMBER with "Next action: agent",
# and records its blockers. Prints the number.
set -euo pipefail
kind=(--label feature)
if [ "${1:-}" = --bug ]; then
  case "${2:-}" in 3 | 4) ;; *) echo "file-issue.sh: --bug takes the severity, 3 or 4" >&2; exit 2 ;; esac
  kind=(--label bug --label "severity: $2")
  shift 2
fi
title=$1 body=$2 milestone=$3 after=$4
if [ "${kind[1]}" = bug ] && ! grep -qiE '^[[:space:]>*-]*\**requirements?\**:' "$body"; then
  echo "file-issue.sh: a bug names the requirements it is against: a line 'Requirements: ID, ...' (or 'none')" >&2
  exit 2
fi
shift 4
export GH_TOKEN="${GH_TOKEN:-$(bash /c/scratch/github-apps/app-token.sh chasingdaylight)}"
R=chasingdaylight/skein

url=$(gh issue create --repo "$R" --title "$title" "${kind[@]}" --label agent --milestone "$milestone" --body-file "$body" < /dev/null | tail -1)
number=${url##*/}
for blocker in "$@"; do
  id=$(gh api "repos/$R/issues/$blocker" --jq .id < /dev/null)
  gh api -X POST "repos/$R/issues/$number/dependencies/blocked_by" -F "issue_id=$id" < /dev/null > /dev/null
done

project=$(gh project view 1 --owner chasingdaylight --format json --jq .id < /dev/null)
item=$(gh project item-add 1 --owner chasingdaylight --url "$url" --format json --jq .id < /dev/null)
after_item=$(gh project item-list 1 --owner chasingdaylight --limit 1000 --format json --jq ".items[] | select(.content.number == $after) | .id" < /dev/null)
gh api graphql -f query='mutation($p: ID!, $i: ID!, $a: ID!) { updateProjectV2ItemPosition(input: {projectId: $p, itemId: $i, afterId: $a}) { clientMutationId } }' -f p="$project" -f i="$item" -f a="$after_item" < /dev/null > /dev/null

field() { gh project field-list 1 --owner chasingdaylight --format json --jq "$1" < /dev/null; }
next=$(field '.fields[] | select(.name == "Next action") | .id')
agent=$(field '.fields[] | select(.name == "Next action") | .options[] | select(.name == "agent") | .id')
gh project item-edit --id "$item" --project-id "$project" --field-id "$next" --single-select-option-id "$agent" < /dev/null > /dev/null
echo "$number"

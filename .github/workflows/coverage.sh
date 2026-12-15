#!/usr/bin/env bash
# coverage.sh: code coverage of Skein's Zig code by kcov on the tests (#466;
# docs/swe/stp.md). kcov and `codestyle --coverage` are validated first on
# .github/coverage/known.zig, a file of known coverage. Then the tests run
# under kcov; the report goes to .coverage/: kcov's HTML, its Cobertura XML
# (cobertura.xml) and gaps.txt, the files and functions no test compiles.
# Measured, with no target: only a failed test or validation fails it.
# cspell:ignore fllvm femit Dkcov
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
rm -rf .coverage
mkdir -p .coverage

# The Cobertura report kcov wrote under $1
report() {
  local k
  k=$(find "$1" -path '*kcov-merged*' -name cobertura.xml | head -1)
  [ -n "$k" ] || k=$(find "$1" -name cobertura.xml | head -1)
  [ -n "$k" ] || { echo "::error::kcov wrote no Cobertura report under $1"; exit 1; }
  echo "$k"
}

# The hits of line $2 in Cobertura report $1; empty when it lists none
hits() {
  grep -oE "<line number=\"$2\" hits=\"[0-9]+\"" "$1" | head -1 | sed -E 's/.*hits="([0-9]+)"/\1/' || true
}

# validation: the known file, built as Skein's tests are (LLVM, Debug)
s=$(mktemp -d)
cp .github/coverage/known.zig "$s/"
(cd "$s" && zig test -fllvm --test-no-exec -femit-bin=known-test known.zig)
kcov --include-path="$s/known.zig" "$s/out" "$s/known-test"
k=$(report "$s/out")
bad=0
while IFS=: read -r n kind; do
  h=$(hits "$k" "$n")
  case "$kind" in
    hit) [ -n "$h" ] && [ "$h" -gt 0 ] || { echo "::error::kcov did not report line $n of known.zig as run (hits: ${h:-none})"; bad=1; } ;;
    missed) [ "$h" = 0 ] || { echo "::error::kcov did not report line $n of known.zig as not run (hits: ${h:-none})"; bad=1; } ;;
  esac
done < <(grep -nE '// kcov: (hit|missed)$' .github/coverage/known.zig | sed -E 's/^([0-9]+):.*kcov: ([a-z]+)$/\1:\2/')
gaps=$(zig build codestyle -- --coverage "$k" "$s/known.zig")
if ! grep -q 'CV002: never: ' <<< "$gaps" || [ "$(grep -c ': warning CV' <<< "$gaps")" != 1 ]; then
  echo "$gaps"
  echo "::error::codestyle --coverage did not report the function never of known.zig, alone"
  bad=1
fi
rm -rf "$s"
[ "$bad" = 0 ] || exit 1
echo "kcov and codestyle --coverage: validated on the known file"

# Skein's tests
zig build -Dkcov=true
kcov --include-path="$root/src" .coverage/kcov zig-out/bin/skein-test
k=$(report .coverage/kcov)
cp "$k" .coverage/cobertura.xml
zig build codestyle -- --coverage .coverage/cobertura.xml src > .coverage/gaps.txt
zig build codestyle -- --coverage .coverage/cobertura.xml --github src | grep '^::' || true

rate=$(grep -oE '<coverage [^>]*line-rate="[0-9.]+"' .coverage/cobertura.xml | head -1 | sed -E 's/.*line-rate="([0-9.]+)"/\1/')
covered=$(grep -oE '<coverage [^>]*lines-covered="[0-9]+"' .coverage/cobertura.xml | head -1 | sed -E 's/.*lines-covered="([0-9]+)"/\1/')
valid=$(grep -oE '<coverage [^>]*lines-valid="[0-9]+"' .coverage/cobertura.xml | head -1 | sed -E 's/.*lines-valid="([0-9]+)"/\1/')
line="Line coverage of src/ by the tests: $(awk -v r="${rate:-0}" 'BEGIN { printf "%.1f", r * 100 }')% (${covered:-?} of ${valid:-?} lines); $(tail -1 .coverage/gaps.txt | sed 's/^codestyle --coverage: //')"
echo "$line"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  { echo "## Code coverage"; echo; echo "$line. The report is the coverage artifact."; } >> "$GITHUB_STEP_SUMMARY"
fi

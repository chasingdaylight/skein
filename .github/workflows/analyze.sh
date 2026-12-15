#!/usr/bin/env bash
# analyze.sh TOOL [BIN]: one static analyzer of the coding standard (#456;
# docs/swe/coding-standard.md): codestyle (Skein's own, run by zig build),
# ziglint, zwanzig or zlint, BIN its program. The analyzer is validated
# first: run on .github/analyzers/faults.zig, it must report each rule
# expected.txt lists for it. Then it reads Skein, its report in
# .static-analysis/TOOL.txt: a finding fails a gating analyzer; zlint is
# advisory, and only counts them.
set -uo pipefail
cd "$(dirname "$0")/../.."
source .github/workflows/analyzers.sh
tool=$1
bin=${2:-}
root=$PWD
mkdir -p .static-analysis

# The findings of the analyzer on the paths given, one a line: its rule, a
# tab, and the finding as the analyzer printed it
findings() {
  case "$tool" in
    codestyle)
      zig build codestyle -- "$@" 2>&1 | grep -E ': error CS[0-9]{3}:' | sed -E 's/^(.*: error (CS[0-9]{3}):.*)$/\2\t\1/' ;;
    ziglint)
      "$bin" $(for r in $ZIGLINT_IGNORE; do echo --ignore "$r"; done) "$@" 2>&1 | grep -E '^Z[0-9]{3}: ' | sed -E 's/^((Z[0-9]{3}): .*)$/\2\t\1/' ;;
    zwanzig)
      "$bin" --config "$root/.zwanzig.json" "$@" 2>&1 | grep -E '^[^ ]+\.zig:[0-9]+:[0-9]+: (warning|error): \[' | sed -E 's/^(.*\[([a-z-]+)\].*)$/\2\t\1/' ;;
    zlint)
      "$bin" -c "$root/zlint.json" --format github "$@" 2>&1 | grep -E '^::(warning|error) ' | sed -E 's/^(.*title=([a-z-]+)::.*)$/\2\t\1/' ;;
    *) echo "analyze.sh: no analyzer $tool"; exit 2 ;;
  esac
}

# validation: the known faults, in a folder of their own (zlint reads folders)
sample=$(mktemp -d)
cp .github/analyzers/faults.zig "$sample/"
case "$tool" in
  # zig build runs from Skein's root
  codestyle) found=$(findings "$sample/faults.zig") ;;
  zlint) found=$(cd "$sample" && findings .) ;;
  *) found=$(cd "$sample" && findings faults.zig) ;;
esac
found=$(cut -f1 <<< "$found" | sort -u)
rm -rf "$sample"
missing=0
for rule in $(awk -v t="$tool" '$1 == t { print $2 }' .github/analyzers/expected.txt); do
  if ! grep -qx -- "$rule" <<< "$found"; then
    echo "::error::$tool did not report $rule in .github/analyzers/faults.zig"
    missing=1
  fi
done
[ "$missing" = 0 ] || exit 1
echo "$tool: validated on the known faults"

# Skein; ziglint and zlint pass a path they cannot read without a finding
for p in $ANALYZED; do
  [ -e "$p" ] || { echo "::error::analyze.sh: no $p to analyze"; exit 1; }
done
findings $ANALYZED | cut -f2- > ".static-analysis/$tool.txt"
n=$(wc -l < ".static-analysis/$tool.txt")
echo "$tool: $n findings"
if [ "$n" -gt 0 ]; then
  if [ "$tool" = zlint ]; then
    echo "::notice::zlint, advisory: $n findings, in the static-analysis artifact"
  else
    cat ".static-analysis/$tool.txt"
    echo "::error::$tool: $n findings; fix each, or suppress it with its reason (docs/swe/coding-standard.md)"
    exit 1
  fi
fi

#!/usr/bin/env bash
# check.sh SKEIN [BROWSER]: renders tools/mermaid/check/ with SKEIN as a
# standalone page, loads it in a headless Chromium browser (google-chrome by
# default) and checks that mermaid.js drew every diagram, none as an error.
# The validation of the mermaid.js Skein carries (SWE-211; docs/swe/sdp.md,
# components), run by CI and by the mermaid-updates pull requests.
set -euo pipefail
skein=$1
browser=${2:-google-chrome}
here=$(cd "$(dirname "$0")" && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

"$skein" render --root "$here/check" --format document --out "$out" > /dev/null
page="$out/docs/diagrams.html"
want=$(grep -c '<pre class="mermaid">' "$page")
# on Windows (Git Bash) the browser takes the page's Windows path
if command -v cygpath > /dev/null; then url="file:///$(cygpath -m "$page")"; else url="file://$page"; fi
# the virtual time lets the page's scripts run before the DOM is written out
dom=$("$browser" --headless=new --disable-gpu --no-sandbox --virtual-time-budget=15000 --dump-dom "$url" 2> /dev/null)
# a diagram mermaid cannot read is drawn too, as its error diagram
count() { grep -o "$1" <<< "$dom" | wc -l | tr -d ' ' || true; }
drawn=$(count '<svg[^>]*id="mermaid-[^"]*"')
errors=$(count 'aria-roledescription="error"')
echo "mermaid $(cat "$here/../../vendor/mermaid/VERSION"): $drawn of $want diagrams drawn, $errors errors"
[ "$want" -gt 0 ] && [ "$drawn" = "$want" ] && [ "$errors" = 0 ]

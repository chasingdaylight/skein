#!/usr/bin/env bash
# fuzz.sh [N]: the fuzz tests (#494), N inputs of the fuzzer's each (50K).
# Zig 0.17.1 exits 0 when a fuzz test fails under a limit (#632), so the
# failure is read from its output: the run fails, and the input that failed
# is kept in .fuzz/ (the run's artifact) and shown, for the test's corpus.
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1
mkdir -p .fuzz
zig build fuzz --fuzz="${1:-50K}" 2>&1 | tee .fuzz/log.txt
status=${PIPESTATUS[0]}
if grep -qE "^error: test '.*' (terminated|failed)|^failed command:" .fuzz/log.txt; then
  grep -E "^error: test '" .fuzz/log.txt | while read -r line; do echo "::error::$line"; done
  if [ -f .zig-cache/f/crash ]; then
    # the fuzzer's bytes: the input's length (4 bytes, little-endian), then the input
    cp .zig-cache/f/crash .fuzz/crash
    read -r a b c d < <(head -c 4 .fuzz/crash | od -An -tu1)
    n=$((a | b << 8 | c << 16 | d << 24))
    tail -c +5 .fuzz/crash | head -c "$n" > .fuzz/input
    echo "the input ($n bytes, in .fuzz/input), as a Zig string (its first 4 KiB):"
    head -c 4096 .fuzz/input | od -An -v -tx1 | tr -s ' \n' ' ' | sed -E 's/ ([0-9a-f]{2})/\\x\1/g; s/^/"/; s/ *$/"/'
    echo
  fi
  exit 1
fi
exit "$status"

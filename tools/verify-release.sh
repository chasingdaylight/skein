#!/usr/bin/env bash
# verify-release.sh DIR FILE
# Checks FILE, a file of a Skein release downloaded into DIR with the
# release's SHA256SUMS and SHA256SUMS.asc: its sum; the signature of the sums
# by the key in SIGNING-KEY.asc, taken from this script's own checkout, not
# from the download; and GitHub's attestation of FILE. The signature is
# checked when gpg is installed, the attestation when gh is and GH_TOKEN is
# set; at least one of them must be. Releases from 0.2.0 on have both (#504).
set -euo pipefail
dir=$1
file=$2
key="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/SIGNING-KEY.asc"
cd "$dir"
fail() {
  echo "::error::$file: $1"
  exit 1
}

want=$(awk -v f="$file" '$2 == f || $2 == "*" f { print $1 }' SHA256SUMS)
[ -n "$want" ] || fail "SHA256SUMS has no sum of it"
if command -v sha256sum > /dev/null; then
  got=$(sha256sum -- "$file" | cut -d' ' -f1)
else
  got=$(shasum -a 256 -- "$file" | cut -d' ' -f1)
fi
[ "$got" = "$want" ] || fail "its SHA-256 is $got, and SHA256SUMS says $want: the download is not the release's"

checked=""
if command -v gpg > /dev/null; then
  [ -f SHA256SUMS.asc ] || fail "the release has no SHA256SUMS.asc to check its sums with"
  GNUPGHOME=$(mktemp -d)
  export GNUPGHOME
  gpg --batch --quiet --import "$key" 2> /dev/null
  if ! gpg --batch --quiet --verify SHA256SUMS.asc SHA256SUMS 2> /dev/null; then
    rm -rf "$GNUPGHOME"
    fail "SHA256SUMS.asc is not a good signature of SHA256SUMS by the key in SIGNING-KEY.asc"
  fi
  rm -rf "$GNUPGHOME"
  checked=", the signature of SHA256SUMS"
fi
if command -v gh > /dev/null && [ -n "${GH_TOKEN:-}" ]; then
  gh attestation verify "$file" --repo chasingdaylight/skein > /dev/null 2>&1 ||
    fail "GitHub has no attestation of it by a workflow of chasingdaylight/skein"
  checked="$checked, its attestation"
fi
[ -n "$checked" ] || fail "neither gpg, nor gh with GH_TOKEN, is here to check the release's signature or attestation"
echo "$file is good: its SHA-256 sum$checked"

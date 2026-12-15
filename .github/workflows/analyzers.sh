# The static analyzers' versions and settings (#456;
# docs/swe/coding-standard.md), sourced by analyze.sh and ci.yml. Updating one is a change of its own, with what its
# new version finds.
ZWANZIG_VERSION=v0.18.0
# built from the commit of that tag, for any x86-64: the release's binary
# needs AVX-512, which some runners lack (#630)
ZWANZIG_COMMIT=b218fbc416d7360433f2a5598d02feb58b083a91
ZIGLINT_VERSION=v0.9.0
# of its Linux x64 archive; its attestation is checked too
ZIGLINT_SHA256=997f1c5dd15938bd189ae0231767d3b58a8d21f574e117048d3399a78d727e6b
# zlint is built from a commit of its source (its releases lag Zig)
ZLINT_COMMIT=9e309c868b25ac7a795a2697f838ea3fd1d414d0
# what they read: the program, its build, its tools and the site's generator
ANALYZED="src tools build site/gen"
# ziglint's rules Skein does not adopt (the coding standard says why);
# zwanzig's and zlint's are in .zwanzig.json and zlint.json
ZIGLINT_IGNORE="Z004 Z017 Z020 Z023 Z024 Z030 Z035"

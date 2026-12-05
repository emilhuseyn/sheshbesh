#!/usr/bin/env bash
# Runs the gno tests inside the toolchain's examples workspace, where every
# dependency (avl, ufmt, txlink, uassert...) resolves locally.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
ex="$here/.toolchain/gno/examples/gno.land"
rm -rf "$ex/p/nardy" "$ex/r/nardy"
mkdir -p "$ex/p/nardy" "$ex/r/nardy"
cp -r "$here/gno/p/backgammon" "$ex/p/nardy/backgammon"
cp -r "$here/gno/r/sheshbesh" "$ex/r/nardy/sheshbesh"
export GNOROOT="$here/.toolchain/gno"
gno="$here/.toolchain/bin/gno.exe"
[ -x "$gno" ] || gno="$here/.toolchain/bin/gno"
cd "$here/.toolchain/gno/examples"
"$gno" test "$@" ./gno.land/p/nardy/backgammon ./gno.land/r/nardy/sheshbesh

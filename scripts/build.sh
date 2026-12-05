#!/usr/bin/env bash
# Makes a deployable copy of the package and realm under your namespace (your
# g1 address, or a name you registered), with the tests left out, plus a copy
# of the helper page that points at the deployed realm. If the local toolchain
# is present it first runs the full test suite on the namespaced copy.
#
# Usage: bash scripts/build.sh <namespace> [helper-url]
set -euo pipefail
ns="${1:?usage: build.sh <namespace> [helper-url]}"
helper="${2:-}"
[[ "$ns" =~ ^[a-z0-9_]+$ ]] || { echo "namespace must be lowercase letters, digits or _" >&2; exit 1; }
if [ -n "$helper" ] && ! [[ "$helper" =~ ^https://[^\ \(\)\<\>\"]+$ ]]; then
	echo "helper URL must be a plain https:// URL" >&2; exit 1
fi
here="$(cd "$(dirname "$0")/.." && pwd)"
out="$here/build/$ns"
rm -rf "$out"
mkdir -p "$out/p" "$out/r" "$out/web"
cp -r "$here/gno/p/backgammon" "$out/p/"
cp -r "$here/gno/r/sheshbesh" "$out/r/"
cp "$here/docs/index.html" "$out/web/"

mapfile -t files < <(find "$out" -type f \( -name '*.gno' -o -name '*.toml' -o -name '*.html' \))
sed -i "s#gno.land/p/nardy/#gno.land/p/$ns/#g; s#gno.land/r/nardy/#gno.land/r/$ns/#g; s#/r/nardy/sheshbesh#/r/$ns/sheshbesh#g" "${files[@]}"
if [ -n "$helper" ]; then
	sed -i "s#^var helperURL = \".*\"#var helperURL = \"$helper\"#" "$out/r/sheshbesh/render.gno"
fi
if grep -rln "nardy" "$out"; then
	echo "the files above still mention the placeholder namespace" >&2; exit 1
fi

# test the namespaced copy where the toolchain resolves every import
gno="$here/.toolchain/bin/gno.exe"
[ -x "$gno" ] || gno="$here/.toolchain/bin/gno"
if [ -x "$gno" ]; then
	ex="$here/.toolchain/gno/examples/gno.land"
	rm -rf "$ex/p/$ns" "$ex/r/$ns"
	mkdir -p "$ex/p/$ns" "$ex/r/$ns"
	cp -r "$out/p/backgammon" "$ex/p/$ns/"
	cp -r "$out/r/sheshbesh" "$ex/r/$ns/"
	(cd "$here/.toolchain/gno/examples" && GNOROOT="$here/.toolchain/gno" "$gno" test "./gno.land/p/$ns/backgammon" "./gno.land/r/$ns/sheshbesh")
	rm -rf "$ex/p/$ns" "$ex/r/$ns"
else
	echo "no local toolchain: skipped the namespaced test run" >&2
fi

rm -f "$out"/p/backgammon/*_test.gno "$out"/r/sheshbesh/*_test.gno
echo "built $out"
echo "  gno.land/p/$ns/backgammon  <- $out/p/backgammon"
echo "  gno.land/r/$ns/sheshbesh   <- $out/r/sheshbesh"
echo "  helper page                <- $out/web/index.html"

#!/usr/bin/env bash
# Local demo devnet for the video: copies the packages and the demo seed into
# build/demo<step> and runs gnodev on it. Step 0 is the state before the
# recorded moves, step 1 the state after them.
# Usage: bash video/serve.sh <step> <web-port> <rpc-port>
set -euo pipefail
step="$1"; web="$2"; rpc="$3"
here="$(cd "$(dirname "$0")/.." && pwd)"
ws="$here/build/demo$step"
rm -rf "$ws"; mkdir -p "$ws"
cp -r "$here/gno/." "$ws/"
rm -f "$ws"/p/backgammon/*_test.gno "$ws"/r/sheshbesh/*_test.gno
sed "s/const demoStep = 0/const demoStep = $step/" "$here/video/zz_demo_seed.gno" > "$ws/r/sheshbesh/zz_demo_seed.gno"
gnodev="$here/.toolchain/bin/gnodev.exe"; [ -x "$gnodev" ] || gnodev="$here/.toolchain/bin/gnodev"
cd "$ws"
GNOROOT="$here/.toolchain/gno" exec "$gnodev" local -root "$here/.toolchain/gno" -no-watch \
	-web-listener "127.0.0.1:$web" -node-rpc-listener "127.0.0.1:$rpc"

#!/usr/bin/env bash
# Deploys the copy made by build.sh to the Onyx testnet: first the backgammon
# package, then the realm. Each addpkg is simulated before it is broadcast, so a
# shortfall in gas or deposit fails without spending anything.
#
# Usage: bash scripts/deploy.sh <gnokey-key-name> <namespace> [only]
#   pass "only" as the third argument for a dry run (simulate, do not send)
set -euo pipefail
key="${1:?usage: deploy.sh <gnokey-key-name> <namespace> [only]}"
ns="${2:?usage: deploy.sh <gnokey-key-name> <namespace> [only]}"
sim="test"
[ "${3:-}" = "only" ] && sim="only"
here="$(cd "$(dirname "$0")/.." && pwd)"
out="$here/build/$ns"
[ -d "$out/r/sheshbesh" ] || { echo "run: bash scripts/build.sh $ns" >&2; exit 1; }

gnokey="${GNOKEY:-gnokey}"
for c in "$here/.toolchain/bin/gnokey.exe" "$here/.toolchain/bin/gnokey"; do
	[ -x "$c" ] && gnokey="$c" && break
done
remote="https://rpc.onyx.testnets.gno.land:443"
net=(-chainid onyx-1 -remote "$remote")
# gas price floor on onyx: 1ugnot per 1000 gas; storage: 100ugnot per byte
tx=(-gas-wanted 300000000 -gas-fee 300000ugnot -max-deposit 100000000ugnot -simulate "$sim" -broadcast)

addr="$("$gnokey" list | grep "\. $key " | grep -o "g1[0-9a-z]\{38\}" | head -1 || true)"
[ -n "$addr" ] || { echo "no gnokey key named $key" >&2; exit 1; }
if [[ "$ns" == g1* ]] && [ "$ns" != "$addr" ]; then
	echo "namespace $ns is another account's address; $key is $addr" >&2; exit 1
fi
echo "$key is $addr, balance:"
"$gnokey" query "bank/balances/$addr" -remote "$remote" 2>/dev/null | tail -1 || true

"$gnokey" maketx addpkg -pkgpath "gno.land/p/$ns/backgammon" -pkgdir "$out/p/backgammon" "${tx[@]}" "${net[@]}" "$key"
"$gnokey" maketx addpkg -pkgpath "gno.land/r/$ns/sheshbesh" -pkgdir "$out/r/sheshbesh" "${tx[@]}" "${net[@]}" "$key"

[ "$sim" = "only" ] && { echo "dry run done"; exit 0; }
echo "status (Onyx enables new packages a few seconds after addpkg):"
"$gnokey" query vm/qpkgmeta_json -data "gno.land/r/$ns/sheshbesh" -remote "$remote" | tail -2 || true
echo "live: https://onyx.testnets.gno.land/r/$ns/sheshbesh"

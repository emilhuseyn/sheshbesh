# One command for the deployer, in Windows PowerShell (gnokey asks for the
# key's password in this window, once per transaction):
#   .\scripts\go-live.ps1 sheshbesh            # build, test, then deploy to Onyx
#   .\scripts\go-live.ps1 sheshbesh -DryRun    # the same, but only simulate
#   .\scripts\go-live.ps1 sheshbesh -GasWanted 600000000   # if a simulation
#       reports out of gas, rerun with the "suggested gas-wanted" it printed
#   add -RealmOnly if the backgammon package is already live and only the realm failed
# It builds the namespaced copy under the key's address with scripts/build.sh
# (through Git Bash, which also re-runs every test on that copy), then sends
# the two addpkg transactions. Each one is simulated before it is broadcast,
# so a shortfall in gas or GNOT fails without spending anything.
param(
	[Parameter(Mandatory = $true)][string]$Key,
	[string]$Helper = "https://emilhuseyn.github.io/sheshbesh/",
	[long]$GasWanted = 300000000,
	[switch]$DryRun,
	[switch]$RealmOnly
)
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $PSScriptRoot
$gnokey = Join-Path $here ".toolchain\bin\gnokey.exe"
$bash = "C:\Program Files\Git\bin\bash.exe"
$remote = "https://rpc.onyx.testnets.gno.land:443"

$line = & $gnokey list | Select-String -Pattern ("^\d+\. " + [regex]::Escape($Key) + " ")
if (-not $line) { throw "no gnokey key named $Key. Make one first: & `"$gnokey`" add $Key" }
$addr = [regex]::Match($line.Line, "g1[0-9a-z]{38}").Value
Write-Host "$Key is $addr, balance:"
& $gnokey query "bank/balances/$addr" -remote $remote | Select-Object -Last 1

& $bash (($here -replace '\\', '/') + "/scripts/build.sh") $addr $Helper
if ($LASTEXITCODE -ne 0) { throw "build or tests failed: nothing was sent" }

$out = Join-Path $here "build\$addr"
$sim = "test"
if ($DryRun) { $sim = "only" }
# gas price floor on Onyx: 1ugnot per 1000 gas; storage: 100ugnot per byte
$fee = [math]::Ceiling($GasWanted / 1000)
$tx = @("-gas-wanted", "$GasWanted", "-gas-fee", "${fee}ugnot", "-max-deposit", "100000000ugnot",
	"-simulate", $sim, "-broadcast", "-chainid", "onyx-1", "-remote", $remote)
if (-not $RealmOnly) {
	& $gnokey maketx addpkg -pkgpath "gno.land/p/$addr/backgammon" -pkgdir (Join-Path $out "p\backgammon") @tx $Key
	if ($LASTEXITCODE -ne 0) { throw "the backgammon package was not deployed" }
}
& $gnokey maketx addpkg -pkgpath "gno.land/r/$addr/sheshbesh" -pkgdir (Join-Path $out "r\sheshbesh") @tx $Key
if ($LASTEXITCODE -ne 0) { throw "the sheshbesh realm was not deployed" }

if ($DryRun) { Write-Host "dry run done: nothing was sent"; exit 0 }
Write-Host "live: https://onyx.testnets.gno.land/r/$addr/sheshbesh"

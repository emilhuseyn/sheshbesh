# Sheshbesh

**Backgammon at the tavern, on gno.land.** In Baku's courtyards and teahouses the game is *nərd*, also called *şeş-beş* ("six-five", after its most famous roll). Sheshbesh puts the whole game on chain: the board, the rules, the dice and the ladder all live in a Gno realm, and you play it in gnoweb with one click per turn.

- **Live realm (Onyx testnet):** https://onyx.testnets.gno.land/r/NAMESPACE/sheshbesh
- **Rules package:** https://onyx.testnets.gno.land/p/NAMESPACE/backgammon
- **Duel helper:** https://emilhuseyn.github.io/sheshbesh/
- **Demo video (3:25, captions only):** https://youtu.be/HLfM6Vvi-KU

![A Sheshbesh board as the realm renders it](docs/board.svg)

## What you can do

- **Practice against the house.** Click *Start a practice game* in the lobby. Each turn the page shows your dice, the board in your own point numbers, and the coach's six favourite moves as transaction links: click one, your wallet signs, and the house bot replies in the same transaction. You can also open *All legal moves* or type a move in standard notation (`24/18 13/11`, `bar/22`, `6/off`, `8/5(2)`).
- **Play a rated duel against another player.** Open a duel from the helper page and share the lobby. Whoever joins plays Black. Each move is one transaction, and the dice are fair without an oracle (see below). Wins and losses move an Elo rating (K = 32, start 1500) on the ladder.
- **Watch.** The lobby lists open duels, tables in play with pip counts, finished games, the ladder and the house's record. Every game has a page with the board and the full move record, and every player has a page too.
- **Import the rules.** `p/backgammon` is a stateless, self-contained backgammon engine that any realm can import: positions, legal move generation, notation, results, dice from a seed, a heuristic bot and an SVG board.

## Fair dice without an oracle

Dice are the hard part of backgammon on a chain: whoever controls the randomness controls the game. Practice games roll from public data (game, turn, player), which is uniform but predictable, so practice games are not rated.

Rated duels use two interleaved hash chains, one per player:

1. The helper page makes a random secret `s` in your browser and computes `L512 = sha256(s)`, `L511 = sha256(L512)`, ..., `L0`. Only `L0`, the commit, goes on chain when you open or join a duel (the joiner also reveals `L1`).
2. On each of your moves you send the next link up the chain. The realm checks `sha256(new link) == your previous link`, so you can only ever reveal the one value you committed to before the game began.
3. Your dice are `sha256("sheshbesh/duel/" + game + "/" + turn + "/" + your new link + "/" + opponent's last link)`, cut into two fair dice (bytes below 252, mod 6).

Your opponent's link was public before your turn, and yours stays secret until you move. So you cannot steer your dice (your chain was fixed in advance), and your opponent cannot foresee them. You see your own dice just before you move, as at a real table, and the reveal and the move travel in the same transaction: one transaction per turn, no oracle, no waiting for a later block. A player who stalls loses on time: once the move clock runs out the other player can claim the game.

Hash chains as such are not new (other Onyx realms use them for draws). What Sheshbesh adds is two chains interleaved turn by turn, so each player's reveal is also the other player's unpredictable input.

The helper page ([docs/index.html](docs/index.html)) is static: no server, no tracking. It keeps the secrets in your browser's local storage, offers a backup code per game, and turns the realm's links into the right transaction for each step.

## How it is built

| Part | Path | What it does |
|---|---|---|
| Rules engine | [gno/p/backgammon](gno/p/backgammon) | `Position`, `LegalPlays` (bar entry, hitting, bearing off, use as many dice as possible, the larger-die rule, doubles), `ApplyPlay`, notation `Parse`/`Format`, `ResultFor` (single, gammon, backgammon), `RollFrom`, the bot (`Evaluate`, `TopPlays`, `BestPlay`) and `BoardSVG`. |
| Realm | [gno/r/sheshbesh](gno/r/sheshbesh) | Games and players in AVL trees; crossing functions `NewPractice`, `Play`, `OpenDuel`, `JoinDuel`, `CancelDuel`, `Move`, `ClaimTimeout`, `Resign`; Elo; events; and the gnoweb pages (`Render`). |
| Duel helper | [docs/index.html](docs/index.html) | Hash chains in the browser, transaction links for open, join and move. |
| Reference generator | [scripts/refgen.py](scripts/refgen.py) | An independent Python move generator used to check the Gno engine. |
| Demo devnet | [video/](video) | `serve.sh` runs gnodev with seeded sample tables (`zz_demo_seed.gno`, local only, never deployed); `record.py` recorded the demo video from it. |

The board is an SVG drawn by the package and embedded in the page as a data URI, so gnoweb shows it with no external assets. Point numbers on the board are always those of the player to move.

## Testing

```sh
bash scripts/test.sh          # all Gno tests
bash scripts/test.sh -v -run Reference
```

- **Unit tests** for every rule: opening moves, blocked points and hits, entering from the bar against a closed board, the larger-die rule, having to use both dice, bearing off with exact and larger dice, doubles, gammons and backgammons, notation.
- **Differential test.** `scripts/refgen.py` is a separate move generator written in Python that works differently on purpose (each side's board in its own numbering, plain recursion over every dice order, the rules applied as filters at the end). It played 60 random games and wrote 400 positions, 234 with checkers on the bar, 85 bearing off and 69 with doubles. For each one the Gno engine must find exactly the same set of legal results (count and a hash of the sorted results). All 400 match.
- **Realm tests** play whole games through the public functions: a practice game to the end, a rated duel to the end with real hash chains and the expected Elo change, timeouts, resigning, cancelling, wrong callers, wrong links, illegal moves and every page.
- **Bot self-play**: three full games, checking the position stays valid after every turn.
- `scripts/build.sh` re-runs the whole suite on the namespaced copy before anything is deployed.

## Gas

Measured in the Gno test runner (the gas price floor on Onyx is 1 ugnot per 1,000 gas):

| Operation | Gas |
|---|---|
| Legal plays for 3-1 / for 2-2 (the worst case) | about 4M / 23M |
| Bot reply for 3-1 / for 2-2 | about 9.5M / 48M |
| A practice turn (your move checked, then the bot's reply) | about 15M without doubles, up to about 75M when both sides roll doubles (sum of the rows above) |
| Rendering a game page (query, not a transaction) | about 80M of the 3B query limit |

The engine was tuned for this: positions are compared as fixed-size structs rather than strings, the search memoises (position, dice left), and the evaluation is a single pass over two arrays.

## Run it locally

`gno/` is a Gno workspace (`gnowork.toml`) holding both packages under the placeholder namespace `nardy`:

```sh
cd gno
gnodev local -root /path/to/your/gno/checkout
# then open http://127.0.0.1:8888/r/nardy/sheshbesh
```

`scripts/test.sh` expects the gno checkout and binaries in `.toolchain/` (`.toolchain/gno`, `.toolchain/bin/gno`); adjust the paths at its top for another layout.

## Deploy

```sh
bash scripts/build.sh <your-g1-address> https://<your-helper-url>/
bash scripts/deploy.sh <your-gnokey-key> <your-g1-address> only   # dry run
bash scripts/deploy.sh <your-gnokey-key> <your-g1-address>
```

On Windows, `scripts/go-live.ps1 <your-gnokey-key>` does both steps from PowerShell under the key's own address (`-DryRun` to simulate only).

`build.sh` swaps the placeholder namespace for yours, runs the tests on that copy and leaves the tests out of the upload. `deploy.sh` simulates each `addpkg` before it broadcasts. The deployer can later point the duel links at another copy of the helper page with `SetHelperURL`.

## Limits and next steps

- No doubling cube yet; every game is worth 1, 2 or 3 points by result.
- The house bot is a hand-tuned evaluator with one-ply search, good enough to punish loose play but far from a neural net.
- The move clock uses block time, so a duel's clock is only as precise as the chain's.
- If you lose a duel's secret (cleared browser, no backup), you cannot move in that game.
- Next: matches to N points, the cube, tournaments, and a GRC20 prize pool for ladder seasons.

## Credits

Built by Emil Huseynov for the Gnome Tavern Hackathon 2026, with AI assistance (Claude) for code and documentation, directed and reviewed by the author.

Uses these on-chain libraries from the [gno repository](https://github.com/gnolang/gno), all already deployed on gno.land: `p/nt/avl/v0`, `p/nt/seqid/v0`, `p/nt/ufmt/v0` and `p/moul/txlink/v0` in the realm; `p/nt/uassert/v0` and `p/nt/testutils/v0` in the tests; and the Gno standard library (`crypto/sha256`, `encoding/hex`, `encoding/base64`, `chain`, `chain/runtime`). Built and tested with gno, gnodev and gnokey from the same repository.

package sheshbesh

// LOCAL DEMO ONLY, never deployed. Copied into a gnodev workspace by
// video/record.py to seed the tables the demo video shows. Moves are chosen
// by the house bot for both sides and applied with the realm's own game
// logic (playTurn, DuelDice, finish), the same code paths Play and Move use.

import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"time"

	bg "gno.land/p/nardy/backgammon"
	"gno.land/p/nt/testutils/v0"
)

const demoStep = 0 // 0: before the recorded move, 1: after it

var (
	demoAlice = testutils.TestAddress("alice")
	demoBob   = testutils.TestAddress("bob")
	demoCarol = testutils.TestAddress("carol")
)

// demoChain returns links[0..512] of the chain made from a 32-byte secret of
// one repeated byte, as the helper page computes it.
func demoChain(b byte) []string {
	secret := []byte(strings.Repeat(string([]byte{b}), 32))
	links := make([]string, 513)
	h := sha256.Sum256(secret)
	links[512] = hex.EncodeToString(h[:])
	for k := 511; k >= 0; k-- {
		h = sha256.Sum256(h[:])
		links[k] = hex.EncodeToString(h[:])
	}
	return links
}

// demoPlay is Play after its caller check: White's move, then the house.
func demoPlay(g *Game) {
	playTurn(g, bg.White, bg.Plain(bg.BestPlay(g.Pos, bg.White, g.D1, g.D2).Moves))
	for g.Status == Playing {
		g.ToMove = bg.Black
		rollPractice(g)
		record(g, bg.Black, bg.BestPlay(g.Pos, bg.Black, g.D1, g.D2))
		if g.Status != Playing {
			break
		}
		g.ToMove = bg.White
		rollPractice(g)
		if bg.CanMove(g.Pos, bg.White, g.D1, g.D2) {
			break
		}
		record(g, bg.White, bg.Play{Result: g.Pos})
	}
}

func demoPractice(white address, turns int, created int64) *Game {
	g := newGame(Practice, white)
	g.Created = time.Unix(created, 0)
	g.Status = Playing
	rollPractice(g)
	for i := 0; i < turns && g.Status == Playing; i++ {
		demoPlay(g)
	}
	return g
}

// demoMove is Move after its caller check, with the bot's choice of move.
func demoMove(g *Game, links [2][]string) {
	s := sideIndex(g.ToMove)
	reveal := links[s][g.Revealed[s]+1]
	d1, d2, err := DuelDice(g, reveal)
	if err != "" {
		panic(err)
	}
	g.Tip[s] = reveal
	g.Revealed[s]++
	g.D1, g.D2 = d1, d2
	playTurn(g, g.ToMove, bg.Plain(bg.BestPlay(g.Pos, g.ToMove, d1, d2).Moves))
	if g.Status == Playing {
		g.ToMove = g.ToMove.Opponent()
		g.D1, g.D2 = 0, 0
	}
}

// demoDuel is OpenDuel then JoinDuel, then turns moves.
func demoDuel(white, black address, wb, bb byte, turns int) *Game {
	links := [2][]string{demoChain(wb), demoChain(bb)}
	g := newGame(Duel, white)
	g.Tip[0] = links[0][0]
	g.MoveLimit = 24 * time.Hour
	g.Black = black
	g.Tip[1] = links[1][1]
	g.Revealed[1] = 1
	g.Status = Playing
	g.ToMove = bg.White
	addGame(black, g.ID)
	for i := 0; i < turns && g.Status == Playing; i++ {
		demoMove(g, links)
	}
	return g
}

func demoOpen(white address, b byte, hours int) {
	g := newGame(Duel, white)
	g.Tip[0] = demoChain(b)[0]
	g.MoveLimit = time.Duration(hours) * time.Hour
}

func init() {
	// 1: Alice's practice table, the one the video plays
	demoPractice(demoAlice, 3+demoStep, 1765000000)
	// 2: a rated duel Bob won when Alice resigned
	g := demoDuel(demoAlice, demoBob, 0x44, 0x55, 9)
	if g.Status == Playing {
		finish(g, bg.Black, bg.Single, "resigned")
	}
	// 3: a rated duel Carol won from Bob on time
	g = demoDuel(demoBob, demoCarol, 0x66, 0x77, 7)
	if g.Status == Playing {
		finish(g, bg.Black, bg.Single, "timeout")
	}
	// 4: Alice (White, chain 0x11) against Bob (Black, chain 0x22), White to move
	demoDuel(demoAlice, demoBob, 0x11, 0x22, 6+demoStep)
	// 5: Bob's practice table, the house won
	g = demoPractice(demoBob, 2, 1765003600)
	if g.Status == Playing {
		finish(g, bg.Black, bg.Single, "resigned")
	}
	// 6, 7: open duels waiting for a second player
	demoOpen(demoCarol, 0x33, 24)
	demoOpen(demoBob, 0x88, 48)
}

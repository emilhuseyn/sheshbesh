package sheshbesh

import (
	"crypto/sha256"
	"encoding/hex"
	"strconv"
	"strings"
	"testing"

	bg "gno.land/p/nardy/backgammon"
	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
)

var (
	alice = testutils.TestAddress("alice")
	bob   = testutils.TestAddress("bob")
	carol = testutils.TestAddress("carol")
)

// hashChain returns links[0] (the commit) .. links[n] (the secret), where
// sha256(links[k]) == links[k-1], all hex.
func hashChain(secret string, n int) []string {
	links := make([]string, n+1)
	sum := sha256.Sum256([]byte(secret))
	b := make([]byte, 32)
	copy(b, sum[:])
	links[n] = hex.EncodeToString(b)
	for k := n - 1; k >= 0; k-- {
		next := sha256.Sum256(b)
		copy(b, next[:])
		links[k] = hex.EncodeToString(b)
	}
	return links
}

func TestPracticeGameToTheEnd(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	id := NewPractice(cross(cur))
	g := getGame(id)
	uassert.True(t, g.Status == Playing, "status")
	uassert.True(t, g.D1 > 0 && g.D2 > 0, "dice rolled at the start")

	// someone else cannot play alice's table
	testing.SetRealm(testing.NewUserRealm(bob))
	uassert.AbortsContains(t, cur, "only "+alice.String(), func() { Play(cross(cur), id, "13/7") })

	testing.SetRealm(testing.NewUserRealm(alice))
	// an illegal move is refused and changes nothing
	turns := len(g.Turns)
	uassert.AbortsContains(t, cur, "illegal play", func() { Play(cross(cur), id, "1/off 1/off") })
	uassert.Equal(t, turns, len(g.Turns))

	for i := 0; i < 300 && g.Status == Playing; i++ {
		best := bg.BestPlay(g.Pos, bg.White, g.D1, g.D2)
		Play(cross(cur), id, bg.Plain(best.Moves))
		if !g.Pos.Valid() {
			t.Fatal("invalid position")
		}
	}
	uassert.True(t, g.Status == Finished, "status")
	uassert.Equal(t, "bore off", g.How)
	p := getPlayer(alice)
	uassert.Equal(t, 1, p.HouseWins+p.HouseLosses)
	uassert.Equal(t, 1, houseWins+houseLoses)
	// practice games are not rated
	uassert.Equal(t, startRating, p.Rating)

	out := Render("game/" + strconv.Itoa(id))
	uassert.True(t, strings.Contains(out, "Game over."), "game page shows the result")
	uassert.AbortsContains(t, cur, "is over", func() { Play(cross(cur), id, "") })
}

func TestDuelWithHashChains(cur realm, t *testing.T) {
	a := hashChain("alice secret", 400)
	b := hashChain("bob secret", 400)

	testing.SetRealm(testing.NewUserRealm(alice))
	uassert.AbortsContains(t, cur, "64 hex", func() { OpenDuel(cross(cur), "abc", 24) })
	id := OpenDuel(cross(cur), a[0], 24)
	g := getGame(id)
	uassert.True(t, g.Status == Open, "status")
	uassert.True(t, strings.Contains(Render(""), "waits for an opponent"), "lobby lists the open duel")

	uassert.AbortsContains(t, cur, "own duel", func() { JoinDuel(cross(cur), id, b[0], b[1]) })
	testing.SetRealm(testing.NewUserRealm(bob))
	uassert.AbortsContains(t, cur, "does not match", func() { JoinDuel(cross(cur), id, b[0], b[2]) })
	JoinDuel(cross(cur), id, b[0], b[1])
	uassert.True(t, g.Status == Playing, "status")

	// bob cannot move for white, and alice cannot skip a link of her chain
	uassert.AbortsContains(t, cur, "White's turn", func() { Move(cross(cur), id, b[2], "") })
	testing.SetRealm(testing.NewUserRealm(alice))
	uassert.AbortsContains(t, cur, "does not match", func() { Move(cross(cur), id, a[2], "") })

	// the board page computes the dice for a reveal before it is sent
	d1, d2, errStr := DuelDice(g, a[1])
	uassert.Equal(t, "", errStr)
	page := Render("game/" + strconv.Itoa(id) + "?reveal=" + a[1])
	uassert.True(t, strings.Contains(page, "your dice are **"+strconv.Itoa(d1)+"-"+strconv.Itoa(d2)+"**"), "move page shows the dice")

	next := [2]int{1, 2} // next link index for alice, bob
	links := [2][]string{a, b}
	players := [2]address{alice, bob}
	for i := 0; i < 400 && g.Status == Playing; i++ {
		s := sideIndex(g.ToMove)
		link := links[s][next[s]]
		d1, d2, errStr := DuelDice(g, link)
		uassert.Equal(t, "", errStr)
		best := bg.BestPlay(g.Pos, g.ToMove, d1, d2)
		testing.SetRealm(testing.NewUserRealm(players[s]))
		Move(cross(cur), id, link, bg.Plain(best.Moves))
		next[s]++
		uassert.Equal(t, link, g.Tip[s])
	}
	uassert.True(t, g.Status == Finished, "status")
	w := getPlayer(seat(g, g.Winner))
	l := getPlayer(seat(g, g.Winner.Opponent()))
	uassert.Equal(t, 16, g.EloDelta)
	uassert.Equal(t, 1516, w.Rating)
	uassert.Equal(t, 1484, l.Rating)
	uassert.Equal(t, 1, w.Wins)
	uassert.Equal(t, 1, l.Losses)
	uassert.True(t, strings.Contains(Render(""), "| 1 | "), "ladder lists the winner")
	uassert.True(t, strings.Contains(Render(""), ", +16 rating"), "finished list shows the rating gain")
	uassert.False(t, strings.Contains(Render(""), "unhandled verb"), "no broken format verbs")
}

func TestDuelTimeoutAndResign(cur realm, t *testing.T) {
	a := hashChain("alice timeout", 10)
	b := hashChain("carol timeout", 10)
	testing.SetRealm(testing.NewUserRealm(alice))
	id := OpenDuel(cross(cur), a[0], 1)
	testing.SetRealm(testing.NewUserRealm(carol))
	JoinDuel(cross(cur), id, b[0], b[1])

	// alice is on move; carol waits and may not claim early
	uassert.AbortsContains(t, cur, "not run out", func() { ClaimTimeout(cross(cur), id) })
	testing.SkipHeights(2000) // well past one hour
	testing.SetRealm(testing.NewUserRealm(alice))
	uassert.AbortsContains(t, cur, "only the player waiting", func() { ClaimTimeout(cross(cur), id) })
	testing.SetRealm(testing.NewUserRealm(carol))
	ClaimTimeout(cross(cur), id)
	g := getGame(id)
	uassert.True(t, g.Status == Finished, "status")
	uassert.Equal(t, "timeout", g.How)
	uassert.Equal(t, carol, seat(g, g.Winner))

	// resigning
	c := hashChain("alice resign", 10)
	d := hashChain("bob resign", 10)
	testing.SetRealm(testing.NewUserRealm(alice))
	id2 := OpenDuel(cross(cur), c[0], 24)
	testing.SetRealm(testing.NewUserRealm(bob))
	JoinDuel(cross(cur), id2, d[0], d[1])
	testing.SetRealm(testing.NewUserRealm(carol))
	uassert.AbortsContains(t, cur, "not playing", func() { Resign(cross(cur), id2) })
	testing.SetRealm(testing.NewUserRealm(bob))
	Resign(cross(cur), id2)
	uassert.Equal(t, alice, seat(getGame(id2), getGame(id2).Winner))

	// cancelling an open duel
	e := hashChain("alice cancel", 5)
	testing.SetRealm(testing.NewUserRealm(alice))
	id3 := OpenDuel(cross(cur), e[0], 24)
	testing.SetRealm(testing.NewUserRealm(bob))
	uassert.AbortsContains(t, cur, "only the creator", func() { CancelDuel(cross(cur), id3) })
	testing.SetRealm(testing.NewUserRealm(alice))
	CancelDuel(cross(cur), id3)
	uassert.True(t, getGame(id3).Status == Cancelled, "status")
}

func TestRenderPages(t *testing.T) {
	home := Render("")
	for _, want := range []string{"# Sheshbesh", "Start a practice game", "$help&func=NewPractice", "## Ladder"} {
		if !strings.Contains(home, want) {
			t.Fatalf("lobby lacks %q", want)
		}
	}
	if !strings.Contains(Render("rules"), "hash chain") {
		t.Fatal("rules page")
	}
	if !strings.Contains(Render("game/1"), "data:image/svg+xml;base64,") {
		t.Fatal("game page has no board")
	}
	if !strings.Contains(Render("game/999"), "No such game") || !strings.Contains(Render("nope"), "Not found") {
		t.Fatal("missing pages")
	}
	if !strings.Contains(Render("player/"+alice.String()), "Rating") {
		t.Fatal("player page")
	}
}

func TestSetHelperURL(cur realm, t *testing.T) {
	admin = alice // the deployer; in a test the origin caller at init is a stub
	testing.SetRealm(testing.NewUserRealm(bob))
	uassert.AbortsContains(t, cur, "only the deployer", func() { SetHelperURL(cross(cur), "https://example.org/") })
	testing.SetRealm(testing.NewUserRealm(alice))
	uassert.AbortsContains(t, cur, "plain https", func() { SetHelperURL(cross(cur), "javascript:alert(1)") })
	SetHelperURL(cross(cur), "https://example.org/helper/")
	uassert.True(t, strings.Contains(Render(""), "https://example.org/helper/"), "lobby uses the new helper")
}

func TestElo(t *testing.T) {
	uassert.Equal(t, 16, eloGain(1500, 1500))
	if eloGain(1700, 1300) >= 5 || eloGain(1300, 1700) <= 27 {
		t.Fatal("elo expectation")
	}
}

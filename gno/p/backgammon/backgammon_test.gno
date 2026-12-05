package backgammon

import (
	"strings"
	"testing"
)

// build makes a position from checker counts in each side's own numbering.
// Missing checkers are counted as borne off.
func build(white, black map[int]int, whiteBar, blackBar int) Position {
	var pos Position
	for p, n := range white {
		pos.Points[idx(White, p)] += int8(n)
	}
	for p, n := range black {
		pos.Points[idx(Black, p)] -= int8(n)
	}
	pos.Bar[0] = int8(whiteBar)
	pos.Bar[1] = int8(blackBar)
	for _, c := range []Color{White, Black} {
		n := pos.OnBar(c)
		for p := 1; p <= 24; p++ {
			n += pos.Own(c, p)
		}
		pos.Off[side(c)] = int8(Checkers - n)
	}
	return pos
}

func playStrings(plays []Play) []string {
	out := make([]string, len(plays))
	for i, p := range plays {
		out[i] = Plain(p.Moves)
	}
	return out
}

func hasPlay(plays []Play, pos Position, c Color, d1, d2 int, notation string) bool {
	moves, err := Parse(notation)
	if err != nil {
		return false
	}
	got, err := ApplyPlay(pos, c, d1, d2, moves)
	if err != nil {
		return false
	}
	for _, p := range plays {
		if p.Result.Key() == got.Result.Key() {
			return true
		}
	}
	return false
}

func TestStartPosition(t *testing.T) {
	pos := NewPosition()
	if !pos.Valid() {
		t.Fatal("start position invalid")
	}
	if pos.Pips(White) != 167 || pos.Pips(Black) != 167 {
		t.Fatalf("pips %d %d, want 167", pos.Pips(White), pos.Pips(Black))
	}
	if pos.Own(White, 24) != 2 || pos.Own(Black, 24) != 2 || pos.Opp(White, 1) != 2 {
		t.Fatal("back checkers misplaced")
	}
}

func TestOpeningThreeOne(t *testing.T) {
	pos := NewPosition()
	plays := LegalPlays(pos, White, 3, 1)
	if len(plays[0].Moves) != 2 {
		t.Fatalf("want 2 moves, got %d", len(plays[0].Moves))
	}
	if !hasPlay(plays, pos, White, 3, 1, "8/5 6/5") {
		t.Fatalf("8/5 6/5 missing from %v", playStrings(plays))
	}
	// the same play written in the other order and with a hit mark
	moves, _ := Parse("6/5, 8/5")
	if _, err := ApplyPlay(pos, White, 3, 1, moves); err != nil {
		t.Fatalf("6/5 8/5: %v", err)
	}
	// 24/21 and 24/23 lands, but 6/3 6/2 does not use the dice
	moves, _ = Parse("6/3 6/2")
	if _, err := ApplyPlay(pos, White, 3, 1, moves); err == nil {
		t.Fatal("6/3 6/2 accepted for 3-1")
	}
	// 13/10 is legal for one die but the turn needs both
	moves, _ = Parse("13/10")
	if _, err := ApplyPlay(pos, White, 3, 1, moves); err == nil {
		t.Fatal("half a play accepted")
	}
}

func TestBlockedPointAndHit(t *testing.T) {
	pos := NewPosition()
	// White 6-5 from 24: 24/18 is open, 24/19 lands on Black's 6-point (5 checkers)
	if _, ok := pos.Step(White, 24, 5); ok {
		t.Fatal("moved onto a made point")
	}
	if to, ok := pos.Step(White, 24, 6); !ok || to != 18 {
		t.Fatal("24/18 refused")
	}
	// a blot gets hit and goes to the bar
	p := build(map[int]int{13: 15}, map[int]int{19: 1, 1: 14}, 0, 0) // black blot on White's 6
	moves, _ := Parse("13/7 7/6")
	play, err := ApplyPlay(p, White, 6, 1, moves)
	if err != nil {
		t.Fatal(err)
	}
	if !play.Moves[1].Hit || play.Result.OnBar(Black) != 1 {
		t.Fatalf("no hit: %s", Format(play.Moves))
	}
	if Format(play.Moves) != "13/7 7/6*" {
		t.Fatalf("format %q", Format(play.Moves))
	}
}

func TestBarFirst(t *testing.T) {
	// White has a checker on the bar: nothing else may move until it enters.
	p := build(map[int]int{6: 5, 8: 3, 13: 5, 24: 1}, map[int]int{6: 5, 8: 3, 13: 5, 24: 2}, 1, 0)
	if _, ok := p.Step(White, 13, 2); ok {
		t.Fatal("moved with a checker on the bar")
	}
	moves, _ := Parse("bar/23 13/9")
	if _, err := ApplyPlay(p, White, 2, 4, moves); err != nil {
		t.Fatal(err)
	}
	// Black's home board closed: White cannot enter and passes
	closed := build(map[int]int{6: 5, 8: 3, 13: 6}, map[int]int{1: 2, 2: 2, 3: 2, 4: 2, 5: 2, 6: 3, 13: 2}, 1, 0)
	plays := LegalPlays(closed, White, 6, 6)
	if len(plays) != 1 || len(plays[0].Moves) != 0 {
		t.Fatalf("closed board: %v", playStrings(plays))
	}
	if CanMove(closed, White, 3, 5) {
		t.Fatal("entered a closed board")
	}
	if _, err := ApplyPlay(closed, White, 6, 6, nil); err != nil {
		t.Fatalf("pass refused: %v", err)
	}
}

func TestLargerDieRule(t *testing.T) {
	// One White checker on 12. 6 then 3 hits the block on 3, 3 then 6 does too,
	// so only one die can be played: it must be the 6.
	p := build(map[int]int{12: 1}, map[int]int{22: 2, 1: 13}, 0, 0)
	plays := LegalPlays(p, White, 3, 6)
	if len(plays) != 1 || Plain(plays[0].Moves) != "12/6" {
		t.Fatalf("got %v, want [12/6]", playStrings(plays))
	}
	moves, _ := Parse("12/9")
	if _, err := ApplyPlay(p, White, 3, 6, moves); err == nil {
		t.Fatal("smaller die accepted")
	}
}

func TestMustUseBothDice(t *testing.T) {
	// 10/6 is blocked, so 4-2 must be played 10/8/4.
	p := build(map[int]int{10: 1}, map[int]int{19: 2, 1: 13}, 0, 0)
	plays := LegalPlays(p, White, 4, 2)
	if len(plays) != 1 || len(plays[0].Moves) != 2 {
		t.Fatalf("got %v", playStrings(plays))
	}
	moves, _ := Parse("10/8")
	if _, err := ApplyPlay(p, White, 4, 2, moves); err == nil {
		t.Fatal("one die accepted when both can play")
	}
	moves, _ = Parse("10/8/4")
	if _, err := ApplyPlay(p, White, 4, 2, moves); err != nil {
		t.Fatal(err)
	}
}

func TestBearOff(t *testing.T) {
	p := build(map[int]int{3: 1, 1: 1}, map[int]int{1: 15}, 0, 0)
	// 6 takes the 3 off (highest point), 5 then takes the 1 off
	moves, _ := Parse("1/off 3/off")
	play, err := ApplyPlay(p, White, 6, 5, moves)
	if err != nil {
		t.Fatal(err)
	}
	if play.Result.Winner() != White {
		t.Fatal("not won")
	}
	// a checker outside home blocks bearing off
	q := build(map[int]int{7: 1, 2: 1}, map[int]int{1: 15}, 0, 0)
	if _, ok := q.Step(White, 2, 2); ok {
		t.Fatal("bore off with a checker outside home")
	}
	// overshoot is only allowed from the highest point
	r := build(map[int]int{5: 1, 2: 1}, map[int]int{1: 15}, 0, 0)
	if _, ok := r.Step(White, 2, 6); ok {
		t.Fatal("overshoot from a lower point")
	}
	if to, ok := r.Step(White, 5, 6); !ok || to != OffPoint {
		t.Fatal("overshoot from the highest point refused")
	}
}

func TestDoublesFourMoves(t *testing.T) {
	pos := NewPosition()
	plays := LegalPlays(pos, White, 6, 6)
	for _, p := range plays {
		if len(p.Moves) != 4 {
			t.Fatalf("6-6 play with %d moves", len(p.Moves))
		}
		if !p.Result.Valid() {
			t.Fatal("invalid result")
		}
	}
	if !hasPlay(plays, pos, White, 6, 6, "24/18(2) 13/7(2)") {
		t.Fatal("24/18(2) 13/7(2) missing")
	}
}

func TestResults(t *testing.T) {
	won := build(map[int]int{}, map[int]int{12: 15}, 0, 0)
	if won.ResultFor(White) != Gammon {
		t.Fatal("want gammon")
	}
	bg := build(map[int]int{}, map[int]int{12: 14, 22: 1}, 0, 0)
	if bg.ResultFor(White) != Backgammon {
		t.Fatal("want backgammon (checker in winner's home)")
	}
	single := build(map[int]int{}, map[int]int{3: 14}, 0, 0)
	if single.ResultFor(White) != Single {
		t.Fatal("want single")
	}
}

func TestParse(t *testing.T) {
	cases := map[string]string{
		"24/18 13/11":   "24/18 13/11",
		"bar/22,6/off":  "bar/22 6/off",
		"8/5(2) 6/3(2)": "8/5 8/5 6/3 6/3",
		"13/7*/1":       "13/7 7/1",
		"  ":            "",
	}
	for in, want := range cases {
		m, err := Parse(in)
		if err != nil {
			t.Fatalf("%q: %v", in, err)
		}
		if Plain(m) != want {
			t.Fatalf("%q -> %q, want %q", in, Plain(m), want)
		}
	}
	for _, bad := range []string{"24-18", "18/24", "off/3", "3/bar", "8/5(5)", "26/20", "a/b", "6/5(2) 6/5(2) 8/5"} {
		if _, err := Parse(bad); err == nil {
			t.Fatalf("%q accepted", bad)
		}
	}
}

func TestRollFromUniform(t *testing.T) {
	var counts [7]int
	for i := 0; i < 600; i++ {
		a, b := RollFrom([]byte("seed" + itoa(i)))
		counts[a]++
		counts[b]++
	}
	for f := 1; f <= 6; f++ {
		if counts[f] < 150 || counts[f] > 250 {
			t.Fatalf("face %d came %d times of 1200", f, counts[f])
		}
	}
}

// TestBotSelfPlay plays whole games bot against bot and checks every
// position on the way.
func TestBotSelfPlay(t *testing.T) {
	for g := 0; g < 3; g++ {
		pos := NewPosition()
		c := White
		for turn := 0; turn < 400; turn++ {
			d1, d2 := RollFrom([]byte("game" + itoa(g) + "/" + itoa(turn)))
			play := BestPlay(pos, c, d1, d2)
			moves, err := Parse(Plain(play.Moves))
			if err != nil {
				t.Fatal(err)
			}
			checked, err := ApplyPlay(pos, c, d1, d2, moves)
			if err != nil {
				t.Fatalf("game %d turn %d: bot play %q refused: %v", g, turn, Plain(play.Moves), err)
			}
			pos = checked.Result
			if !pos.Valid() {
				t.Fatalf("invalid position after %s", Format(checked.Moves))
			}
			if w := pos.Winner(); w != 0 {
				if w != c {
					t.Fatal("wrong winner")
				}
				break
			}
			c = c.Opponent()
			if turn == 399 {
				t.Fatal("game did not end")
			}
		}
	}
}

func TestFormatPass(t *testing.T) {
	if Format(nil) != "pass" || !strings.Contains(Format([]Move{{From: BarPoint, To: 20, Hit: true}}), "bar/20*") {
		t.Fatal("format")
	}
}

package backgammon

import (
	"crypto/sha256"
	"encoding/hex"
	"sort"
	"strings"
	"testing"
)

// TestAgainstReference checks LegalPlays against an independent Python
// generator (scripts/refgen.py) on positions from random games: the same
// number of distinct results and exactly the same set of results.
func TestAgainstReference(t *testing.T) {
	for i, v := range refVectors {
		pos := Position{Points: v.points, Bar: v.bar, Off: v.off}
		if !pos.Valid() {
			t.Fatalf("vector %d: invalid position", i)
		}
		plays := LegalPlays(pos, v.c, v.d1, v.d2)
		keys := make([]string, len(plays))
		for j, p := range plays {
			keys[j] = p.Result.Key()
		}
		sort.Strings(keys)
		sum := sha256.Sum256([]byte(strings.Join(keys, "")))
		if len(plays) != v.count || hex.EncodeToString(sum[:]) != v.hash {
			t.Fatalf("vector %d (%s %d-%d): %d results, reference has %d", i, v.c.String(), v.d1, v.d2, len(plays), v.count)
		}
	}
}

package empties

import (
	"chain"
	"strings"
	"testing"
)

// gno test does not settle storage deposits, so the tests stand in for the
// chain: they credit the vault with what the chain would lock after a message.
const (
	alice = address("g1qyqszqgpqyqszqgpqyqszqgpqyqszqgp6ry5ky")
	bob   = address("g1pgqsyqspqgqsyqspqgqsyqspqgqsyqsp3vp5n2")
	max   = int64(2000000)
)

// each test gets its own realm path, so its own vault
func newShelf(t *testing.T) *Shelf {
	return New("gno.land/r/test/"+strings.ToLower(t.Name()), max)
}

func charge(s *Shelf, n int64) {
	testing.IssueCoins(s.vault, chain.NewCoins(chain.NewCoin("ugnot", n)))
}

func panics(t *testing.T, want string, f func()) {
	t.Helper()
	defer func() {
		r := recover()
		if r == nil {
			t.Fatalf("expected panic containing %q", want)
		}
		if msg, _ := r.(string); !strings.Contains(msg, want) {
			t.Fatalf("panic %q does not contain %q", msg, want)
		}
	}()
	f()
}

func eq(t *testing.T, what string, want, got int64) {
	t.Helper()
	if want != got {
		t.Fatalf("%s: want %d, got %d", what, want, got)
	}
}

func TestReceiptEqualsCharge(t *testing.T) {
	s := newShelf(t)
	charge(s, 700000) // whatever the realm already holds
	s.Put(alice, "a", "hello")
	eq(t, "pending receipt before the chain bills", 0, s.Owed("a"))
	charge(s, 106600) // chain bills alice after her message
	eq(t, "pending receipt reads live", 106600, s.Owed("a"))
	s.Put(bob, "b", "hi") // next operation settles alice's receipt
	eq(t, "alice settled", 106600, s.Get("a").Paid())
	charge(s, 99900)
	eq(t, "bob pending", 99900, s.Owed("b"))
	// a later charge must not change a settled receipt
	charge(s, 5)
	eq(t, "alice unchanged", 106600, s.Owed("a"))
}

func TestTwoPutsInARow(t *testing.T) {
	s := newShelf(t)
	s.Put(alice, "1", "x")
	charge(s, 1000)
	s.Put(alice, "2", "y")
	charge(s, 2000)
	s.Put(bob, "3", "z")
	eq(t, "first", 1000, s.Owed("1"))
	eq(t, "second", 2000, s.Owed("2"))
	eq(t, "size", 3, int64(s.Size()))
}

func TestTakeWhilePending(t *testing.T) {
	s := newShelf(t)
	s.Put(alice, "a", "x")
	charge(s, 5000)
	s.Take(alice, "a")
	eq(t, "size", 0, int64(s.Size()))
	panics(t, "no entry", func() { s.Owed("a") })
	// a new put after the take starts from a fresh balance
	s.Put(bob, "b", "y")
	charge(s, 700)
	eq(t, "bob", 700, s.Owed("b"))
}

func TestClearWhilePending(t *testing.T) {
	s := newShelf(t)
	s.Put(alice, "a", "x")
	charge(s, 4321)
	panics(t, "attach exactly", func() { s.Clear("a", 0) })
	to, owed := s.Clear("a", 4321)
	if to != alice {
		t.Fatalf("clear pays %s, want alice", to)
	}
	eq(t, "owed", 4321, owed)
	eq(t, "size", 0, int64(s.Size()))
}

func TestOnlyPayerTakes(t *testing.T) {
	s := newShelf(t)
	s.Put(alice, "a", "x")
	charge(s, 100)
	panics(t, "only the wallet that paid", func() { s.Take(bob, "a") })
	eq(t, "still there", 1, int64(s.Size()))
	eq(t, "receipt kept", 100, s.Owed("a"))
}

func TestClearAmounts(t *testing.T) {
	s := newShelf(t)
	s.Put(alice, "a", "x")
	charge(s, 3000)
	s.Put(alice, "b", "y") // settles a
	for _, n := range []int64{0, 2999, 3001, -3000} {
		panics(t, "attach exactly", func() { s.Clear("a", n) })
	}
	_, owed := s.Clear("a", 3000)
	eq(t, "exact", 3000, owed)
}

func TestDustIsClamped(t *testing.T) {
	s := newShelf(t)
	s.Put(alice, "a", "x")
	charge(s, 5000*1000000) // someone sends 5,000 GNOT to the vault
	eq(t, "clamped while pending", max, s.Owed("a"))
	s.Put(bob, "b", "y") // the shelf keeps working
	eq(t, "clamped when settled", max, s.Owed("a"))
	charge(s, 300)
	eq(t, "next receipt exact", 300, s.Owed("b"))
}

func TestNegativeDeltaIsZero(t *testing.T) {
	s := newShelf(t)
	charge(s, 1000)
	s.Put(alice, "a", "x")
	s.open = 2000 // as if the vault shrank since: must clamp to 0, not panic
	eq(t, "clamped to zero", 0, s.Owed("a"))
}

func TestKeys(t *testing.T) {
	s := newShelf(t)
	panics(t, "already used", func() { s.Put(alice, "", "x") })
	s.Put(alice, "k1", "x")
	panics(t, "already used", func() { s.Put(bob, "k1", "y") })
	panics(t, "no entry", func() { s.Take(alice, "nope") })
	panics(t, "no entry", func() { s.Clear("nope", 0) })
	s.Put(alice, "k2", "y")
	s.Put(alice, "k3", "z")
	k := s.Keys(0, 2)
	if len(k) != 2 || k[0] != "k3" || k[1] != "k2" {
		t.Fatalf("keys newest first: %v", k)
	}
	if !s.Has("k1") || s.Has("k9") {
		t.Fatal("Has")
	}
}

func TestGetIsACopy(t *testing.T) {
	s := newShelf(t)
	s.Put(alice, "a", "body")
	charge(s, 42)
	e := s.Get("a")
	e.paid = 999999
	e.body = "changed"
	eq(t, "receipt untouched", 42, s.Owed("a"))
	if s.Get("a").Body() != "body" || s.Get("a").Payer() != alice {
		t.Fatal("entry changed through a copy")
	}
}

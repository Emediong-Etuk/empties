// Package empties records the one thing Gno.land's storage deposit does not:
// who paid for each entry, and exactly how much the chain charged them.
// The signer of a write pays the deposit; the signer of the delete is refunded.
// A Shelf lets only the payer take an entry back, or makes anyone else repay
// the payer in full first. Use it in five lines:
//
//	var shelf = empties.New("gno.land/r/you/app", 2_000_000) // unexported!
//	shelf.Put(payer, key, body)        // payer = the signing wallet
//	shelf.Take(payer, key)             // the chain refunds the payer
//	to, owed := shelf.Clear(key, sent) // then send owed ugnot to `to`
//	shelf.Owed(key)                    // what Clear will cost
//
// Rules: call it only from functions that accept direct wallet calls
// (cur.Previous().IsUserCall()), and do one shelf operation per message.
package empties

import (
	"chain"
	"chain/banker"

	"gno.land/p/nt/avl/v0"
)

// Entry is one stored text and its receipt.
type Entry struct {
	payer address
	paid  int64 // ugnot the chain locked for this entry; final once settled
	body  string
}

func (e Entry) Payer() address { return e.payer }
func (e Entry) Paid() int64    { return e.paid }
func (e Entry) Body() string   { return e.body }

// Shelf must be held in an UNEXPORTED realm variable: its methods change state.
type Shelf struct {
	vault   address   // account where the chain keeps this realm's deposits
	maxPaid int64     // upper bound for one receipt, in ugnot
	entries *avl.Tree // key -> *Entry
	pending string    // key whose receipt is not settled yet
	open    int64     // vault balance just before the pending write
}

// New returns a shelf for the realm at pkgPath.
func New(pkgPath string, maxPaid int64) *Shelf {
	if maxPaid <= 0 {
		panic("empties: maxPaid must be positive")
	}
	return &Shelf{
		vault:   chain.DeriveStorageDepositAddr(pkgPath),
		maxPaid: maxPaid,
		entries: avl.NewTree(),
	}
}

func (s *Shelf) balance() int64 {
	return banker.NewReadonlyBanker().GetCoin(s.vault, "ugnot")
}

// receipt never panics. Anyone can send coins to the vault address, so an
// odd balance must not be able to freeze the shelf: it is clamped instead.
func (s *Shelf) receipt(now int64) int64 {
	d := now - s.open
	if d < 0 {
		return 0
	}
	if d > s.maxPaid {
		return s.maxPaid
	}
	return d
}

// settle finalises the receipt of the previous Put. Every mutation calls it first.
func (s *Shelf) settle() int64 {
	now := s.balance()
	if s.pending != "" {
		if v := s.entries.Get(s.pending); v != nil {
			v.(*Entry).paid = s.receipt(now)
		}
		s.pending = ""
	}
	return now
}

func (s *Shelf) must(key string) *Entry {
	v := s.entries.Get(key)
	if v == nil {
		panic("empties: no entry " + key)
	}
	return v.(*Entry)
}

// Put stores body. payer must be the wallet that signed this message.
func (s *Shelf) Put(payer address, key, body string) {
	now := s.settle()
	if key == "" || s.entries.Has(key) {
		panic("empties: key empty or already used")
	}
	s.entries.Set(key, &Entry{payer: payer, body: body})
	s.pending, s.open = key, now
}

// Take removes an entry for the wallet that paid. The chain refunds the
// signer, who is the payer, so no transfer is needed.
func (s *Shelf) Take(payer address, key string) {
	s.settle()
	if s.must(key).payer != payer {
		panic("empties: only the wallet that paid can take this back")
	}
	s.entries.Remove(key)
}

// Clear removes someone else's entry. The caller must attach exactly Owed(key)
// and forward it to the returned payer. The chain then refunds the caller.
func (s *Shelf) Clear(key string, attached int64) (address, int64) {
	s.settle()
	e := s.must(key)
	if attached != e.paid {
		panic("empties: attach exactly what the payer is owed")
	}
	s.entries.Remove(key)
	return e.payer, e.paid
}

// Owed is the exact ugnot due to the payer if someone else removes the entry.
func (s *Shelf) Owed(key string) int64 {
	e := s.must(key)
	if key == s.pending {
		return s.receipt(s.balance())
	}
	return e.paid
}

// Get returns a copy of an entry, with its receipt as it stands now.
func (s *Shelf) Get(key string) Entry {
	e := s.must(key)
	return Entry{payer: e.payer, paid: s.Owed(key), body: e.body}
}

// Has reports whether key is on the shelf.
func (s *Shelf) Has(key string) bool { return s.entries.Has(key) }

// Size is the number of entries.
func (s *Shelf) Size() int { return s.entries.Size() }

// Keys returns up to count keys, newest first when keys sort by age.
func (s *Shelf) Keys(offset, count int) []string {
	out := []string{}
	s.entries.ReverseIterateByOffset(offset, count, func(k string, _ any) bool {
		out = append(out, k)
		return false
	})
	return out
}

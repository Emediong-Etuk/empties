// Package empties is The Wall: a public board where every note carries a
// receipt of the exact deposit its author paid. Leave a note, take it back,
// and the chain refunds you. The moderator can remove a note only by paying
// its author in full first. There is no pause, owner transfer, withdraw, edit
// or upgrade function.
package empties

import (
	"chain"
	"chain/banker"
	"chain/runtime/unsafe"
	"strings"
	"unicode"
	"unicode/utf8"

	shelves "gno.land/p/g1wa2ujew9r4yzud4wdyf7q375jzg58xfdh0g8vj/empties/v1"
	"gno.land/p/nt/seqid/v0"
)

const (
	self      = "gno.land/r/g1wa2ujew9r4yzud4wdyf7q375jzg58xfdh0g8vj/empties/v1"
	moderator = address("g1wa2ujew9r4yzud4wdyf7q375jzg58xfdh0g8vj")
	site      = "https://empties.vercel.app"
	maxText   = 280
	maxPaid   = int64(2000000) // 2 GNOT; about 2x the largest receipt measured
)

var (
	shelf  = shelves.New(self, maxPaid)
	lastID seqid.ID
)

// Leave pins a note. The chain locks a deposit from your wallet, and the realm
// records how much. Only you can take that deposit back.
func Leave(cur realm, text string) string {
	who := walletOnly(cur)
	noCoins()
	assertText(text)
	id := lastID.Next().String()
	shelf.Put(who, id, text)
	chain.Emit("Leave", "id", id, "payer", who.String())
	return id
}

// TakeBack removes your note. The chain refunds you in the same transaction.
func TakeBack(cur realm, id string) {
	who := walletOnly(cur)
	noCoins()
	shelf.Take(who, id)
	chain.Emit("TakeBack", "id", id, "payer", who.String())
}

// Clear lets the moderator remove spam or illegal content, but only by paying
// the author their exact deposit first. The moderator cannot profit from it.
func Clear(cur realm, id string) {
	who := walletOnly(cur)
	if who != moderator {
		panic("moderator only")
	}
	payer, owed := shelf.Clear(id, unsafe.OriginSend().AmountOf("ugnot"))
	if owed > 0 {
		banker.NewBanker(banker.BankerTypeOriginSend, cur).
			SendCoins(cur.Address(), payer, chain.Coins{chain.NewCoin("ugnot", owed)})
	}
	chain.Emit("Clear", "id", id, "payer", payer.String(),
		"repaid", chain.NewCoin("ugnot", owed).String())
}

// Owed returns the exact ugnot due to the author of a note.
func Owed(id string) int64 { return shelf.Owed(id) }

// walletOnly accepts only a direct call signed by a wallet. That one check
// means the recorded payer is the wallet the chain billed, one message runs
// one operation, and attached coins really reached this realm.
func walletOnly(cur realm) address {
	prev := cur.Previous()
	if !prev.IsUserCall() {
		panic("call this directly from a wallet")
	}
	return prev.Address()
}

func noCoins() {
	if len(unsafe.OriginSend()) != 0 {
		panic("do not attach coins: the chain takes the deposit by itself")
	}
}

func assertText(text string) {
	if len(text) == 0 || len(text) > maxText {
		panic("a note is 1 to 280 bytes")
	}
	if !utf8.ValidString(text) {
		panic("a note must be valid UTF-8")
	}
	if strings.TrimSpace(text) == "" {
		panic("a note cannot be blank")
	}
	for _, r := range text {
		if unicode.IsControl(r) {
			panic("a note cannot contain control characters")
		}
	}
}

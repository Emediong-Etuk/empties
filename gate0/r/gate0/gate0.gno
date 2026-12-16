// Package gate0 is a throwaway realm used only on a local gnodev chain to
// prove that a realm can read its own storage deposit account.
// It is never deployed to testnet or mainnet.
package gate0

import (
	"chain"
	"chain/banker"
	"strconv"

	"gno.land/p/nt/avl/v0"
)

const self = "gno.land/r/empties/gate0"

var (
	vault = chain.DeriveStorageDepositAddr(self)
	items = avl.NewTree()
	next  = 0
)

// Vault returns the storage deposit address of this realm.
func Vault() string { return vault.String() }

// Balance is the ugnot balance of this realm's storage deposit account.
func Balance() int64 {
	return banker.NewReadonlyBanker().GetCoin(vault, "ugnot")
}

// Write stores s and reports the vault balance just before and just after
// the write, inside the same message.
func Write(cur realm, s string) string {
	before := Balance()
	next++
	id := strconv.Itoa(next)
	items.Set(id, s)
	after := Balance()
	chain.Emit("Write", "id", id,
		"before", strconv.FormatInt(before, 10),
		"after", strconv.FormatInt(after, 10))
	return id
}

// Delete removes an item. Anyone may call it: this reproduces the problem.
func Delete(cur realm, id string) {
	before := Balance()
	items.Remove(id)
	chain.Emit("Delete", "id", id, "before", strconv.FormatInt(before, 10))
}

func Render(_ string) string {
	return "gate0: " + strconv.Itoa(items.Size()) + " items, vault " +
		strconv.FormatInt(Balance(), 10) + "ugnot"
}

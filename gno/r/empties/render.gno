package empties

import (
	"chain"
	"chain/banker"
	"strconv"
	"strings"

	"gno.land/p/nt/markdown/sanitize/v0"
)

const web = "/r/g1wa2ujew9r4yzud4wdyf7q375jzg58xfdh0g8vj/empties/v1"

// Render needs no wallet. It never panics on a bad path.
func Render(path string) string {
	switch {
	case path == "":
		return home()
	case path == "proof":
		return proof()
	case strings.HasPrefix(path, "note/"):
		if id := path[5:]; shelf.Has(id) {
			return note(id)
		}
	case strings.HasPrefix(path, "wallet/"):
		if a := address(path[7:]); a.IsValid() {
			return wallet(a)
		}
	}
	return "# Not here\n\nNothing at `" + sanitize.InlineText(path) + "`. [Back to The Wall](" + web + ")\n"
}

func home() string {
	var b strings.Builder
	b.WriteString("# The Wall\n\n")
	b.WriteString("On Gno.land, the deposit you lock to store data goes to whoever deletes it. ")
	b.WriteString("Here every note records who paid and exactly how much, so only its author gets it back.\n\n")
	b.WriteString("**" + strconv.Itoa(shelf.Size()) + " notes** · **" + gnot(vault()) +
		"** held as storage deposit by this realm (live).\n\n")
	b.WriteString("[Leave a note](" + web + "$help&func=Leave) · [Proof](" + web + ":proof) · [Website](" + site + ")\n\n")
	for _, id := range shelf.Keys(0, 10) {
		e := shelf.Get(id)
		b.WriteString("---\n\n> " + sanitize.InlineText(e.Body()) + "\n\n")
		b.WriteString(who(e.Payer()) + " · deposit " + gnot(e.Paid()) + " · [receipt](" + web + ":note/" + id + ")" +
			" · [take back](" + web + "$help&func=TakeBack&id=" + id + ")\n\n")
	}
	if shelf.Size() == 0 {
		b.WriteString("No notes yet.\n")
	}
	return b.String()
}

func note(id string) string {
	e := shelf.Get(id)
	return "# Receipt for note " + id + "\n\n" +
		"> " + sanitize.InlineText(e.Body()) + "\n\n" +
		"| | |\n|---|---|\n" +
		"| Author (paid the deposit) | " + who(e.Payer()) + " |\n" +
		"| Deposit the chain charged | " + gnot(e.Paid()) + " (" + strconv.FormatInt(e.Paid(), 10) + " ugnot) |\n" +
		"| Who can take it back | only the author; the chain refunds the signer |\n" +
		"| If the moderator clears it | the author is paid " + gnot(e.Paid()) + " first, in the same transaction |\n\n" +
		"[Take it back](" + web + "$help&func=TakeBack&id=" + id + ") · [The Wall](" + web + ")\n"
}

func wallet(a address) string {
	var b strings.Builder
	n, total := 0, int64(0)
	for _, id := range shelf.Keys(0, 1000) {
		if e := shelf.Get(id); e.Payer() == a {
			n++
			total += e.Paid()
			b.WriteString("- [" + id + "](" + web + ":note/" + id + ") " + gnot(e.Paid()) + ": " + sanitize.InlineText(e.Body()) + "\n")
		}
	}
	return "# Notes by " + a.String() + "\n\n" + strconv.Itoa(n) + " notes, " + gnot(total) +
		" in deposits (newest 1000 notes scanned).\n\n" + b.String()
}

func proof() string {
	return "# Check this realm yourself\n\n" +
		"1. The chain's own figure for this realm:\n\n" +
		"   `gnokey query vm/qstorage -data " + self + " -remote https://rpc.gno.land:443`\n\n" +
		"2. The realm's deposit account is `" + chain.DeriveStorageDepositAddr(self).String() + "`. " +
		"It holds " + gnot(vault()) + " right now, which must equal the `deposit` above.\n\n" +
		"3. Each `Leave` transaction carries a `StorageDepositEvent`. Its `fee_delta` must equal the note's receipt here.\n\n" +
		"4. Each `TakeBack` must be signed by the wallet that signed the matching `Leave`.\n\n" +
		"5. Each `Clear` must send exactly the receipt to the author, in the same transaction.\n\n" +
		"Run all of it with `node scripts/verify.mjs` from the source repository.\n"
}

func vault() int64 {
	return banker.NewReadonlyBanker().GetCoin(chain.DeriveStorageDepositAddr(self), "ugnot")
}

func who(a address) string {
	s := a.String()
	return "[" + s[:7] + "…" + s[len(s)-4:] + "](" + web + ":wallet/" + s + ")"
}

// gnot formats ugnot as GNOT with all six decimals: amounts here are exact.
func gnot(u int64) string {
	s := strconv.FormatInt(u, 10)
	for len(s) < 7 {
		s = "0" + s
	}
	return s[:len(s)-6] + "." + s[len(s)-6:] + " GNOT"
}

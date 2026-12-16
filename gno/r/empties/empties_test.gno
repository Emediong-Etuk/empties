package empties

import (
	"chain"
	"chain/banker"
	"strings"
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
)

// gno test does not settle storage deposits: chargeVault stands in for the
// chain by crediting the realm's deposit account after each message.
var (
	alice = testutils.TestAddress("alice")
	bob   = testutils.TestAddress("bob")
	evil  = testutils.TestAddress("evil")
)

func send(n int64) {
	if n == 0 {
		testing.SetOriginSend(nil)
		return
	}
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin("ugnot", n)))
}
func chargeVault(n int64) {
	testing.IssueCoins(chain.DeriveStorageDepositAddr(self), chain.NewCoins(chain.NewCoin("ugnot", n)))
}
func bal(a address) int64 { return banker.NewReadonlyBanker().GetCoin(a, "ugnot") }

func fails(t *testing.T, rlm realm, substr string, f func()) {
	t.Helper()
	uassert.AbortsContains(t, rlm, substr, f)
}

func TestLifeCycle(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	testing.SetOriginCaller(alice)
	send(0)
	a := Leave(cross(cur), "first note from alice")
	chargeVault(106600)
	uassert.Equal(t, int64(106600), Owed(a), "pending receipt reads live")

	testing.SetRealm(testing.NewUserRealm(bob))
	testing.SetOriginCaller(bob)
	send(0)
	b := Leave(cross(cur), "bob was here")
	chargeVault(99900)
	uassert.Equal(t, int64(106600), Owed(a), "alice settled")
	uassert.Equal(t, int64(99900), Owed(b))

	// strangers and the moderator cannot take alice's note back
	testing.SetRealm(testing.NewUserRealm(bob))
	testing.SetOriginCaller(bob)
	send(0)
	fails(t, cur, "only the wallet that paid", func() { TakeBack(cross(cur), a) })
	testing.SetRealm(testing.NewUserRealm(moderator))
	testing.SetOriginCaller(moderator)
	send(0)
	fails(t, cur, "only the wallet that paid", func() { TakeBack(cross(cur), a) })
	testing.SetRealm(testing.NewUserRealm(alice))
	testing.SetOriginCaller(alice)
	send(0)
	TakeBack(cross(cur), a)
	uassert.PanicsContains(t, cur, "no entry", func() { Owed(a) })

	// a non-moderator cannot clear
	testing.SetRealm(testing.NewUserRealm(alice))
	testing.SetOriginCaller(alice)
	send(0)
	send(99900)
	fails(t, cur, "moderator only", func() { Clear(cross(cur), b) })

	// the moderator must attach exactly the receipt
	for _, n := range []int64{0, 99899, 99901} {
		testing.SetRealm(testing.NewUserRealm(moderator))
		testing.SetOriginCaller(moderator)
		send(0)
		send(n)
		fails(t, cur, "attach exactly", func() { Clear(cross(cur), b) })
	}
	testing.SetRealm(testing.NewUserRealm(moderator))
	testing.SetOriginCaller(moderator)
	send(0)
	send(99900)
	testing.IssueCoins(chain.PackageAddress(self), chain.NewCoins(chain.NewCoin("ugnot", 99900))) // the attached coins
	before := bal(bob)
	Clear(cross(cur), b)
	uassert.Equal(t, int64(99900), bal(bob)-before, "author paid exactly")
	uassert.Equal(t, 0, shelf.Size())
}

func TestCodeCallersRefused(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	testing.SetOriginCaller(alice)
	send(0)
	id := Leave(cross(cur), "a note to attack")
	// a `maketx run` script is refused the same way; that case runs on a real
	// chain in scripts/chain-test (NewCodeRealm cannot build an /e/ path).
	for _, path := range []string{"gno.land/r/evil/proxy", "gno.land/r/evil/other"} {
		testing.SetRealm(testing.NewCodeRealm(path))
		fails(t, cur, "directly from a wallet", func() { Leave(cross(cur), "hi") })
		fails(t, cur, "directly from a wallet", func() { TakeBack(cross(cur), id) })
		fails(t, cur, "directly from a wallet", func() { Clear(cross(cur), id) })
	}
}

func TestCoinsRefused(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	testing.SetOriginCaller(alice)
	send(0)
	id := Leave(cross(cur), "no coins please")
	send(1)
	fails(t, cur, "do not attach coins", func() { Leave(cross(cur), "hi") })
	fails(t, cur, "do not attach coins", func() { TakeBack(cross(cur), id) })
}

func TestDustClamped(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	testing.SetOriginCaller(alice)
	send(0)
	id := Leave(cross(cur), "dust test")
	chargeVault(5000 * 1000000) // someone sends 5,000 GNOT to the vault
	uassert.Equal(t, maxPaid, Owed(id))
	testing.SetRealm(testing.NewUserRealm(bob))
	testing.SetOriginCaller(bob)
	send(0)
	id2 := Leave(cross(cur), "still works")
	chargeVault(1234)
	uassert.Equal(t, int64(1234), Owed(id2))
	uassert.Equal(t, maxPaid, Owed(id))
}

func TestText(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	testing.SetOriginCaller(alice)
	send(0)
	cases := map[string]string{
		"":                       "1 to 280 bytes",
		strings.Repeat("x", 281): "1 to 280 bytes",
		"   ":                    "blank",
		"bad \xff utf8":          "valid UTF-8",
		"tab\there":              "control characters",
		"line\nbreak":            "control characters",
		"bell\x07":               "control characters",
	}
	for text, want := range cases {
		fails(t, cur, want, func() { Leave(cross(cur), text) })
	}
	Leave(cross(cur), strings.Repeat("é", 140)) // 280 bytes: accepted
	id := Leave(cross(cur), "# heading [link](javascript:alert(1)) <script>x</script> ![img](http://x/y.png)")
	out := Render("note/" + id)
	for _, bad := range []string{"\n# heading", "](javascript", "<script>", "![img]("} {
		uassert.False(t, strings.Contains(out, bad), "unescaped: "+bad)
	}
}

func TestRender(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	testing.SetOriginCaller(alice)
	send(0)
	id := Leave(cross(cur), "render me")
	uassert.True(t, strings.Contains(Render(""), "render me"))
	uassert.True(t, strings.Contains(Render("note/"+id), "Receipt for note "+id))
	uassert.True(t, strings.Contains(Render("wallet/"+alice.String()), "render me"))
	uassert.True(t, strings.Contains(Render("proof"), "vm/qstorage"))
	for _, p := range []string{"note/", "note/zzz", "wallet/", "wallet/g1nope", "wallet/" + strings.Repeat("a", 5000),
		"../../etc", "[x](javascript:alert(1))", "\x00\xff", "note/" + id + "/extra", "proof/x"} {
		out := Render(p)
		uassert.True(t, strings.HasPrefix(out, "# Not here"), "path: "+p)
		uassert.False(t, strings.Contains(out, "](javascript"), "path escaped: "+p)
	}
}

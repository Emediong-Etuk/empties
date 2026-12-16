# Gate 0: a realm can read its own storage deposit account

**Result: all four checks pass.** The receipt design in `p/empties` is safe to build.

- Date: 2026-12-16
- Chain: local `gnodev` (chain id `dev`), built from `gnolang/gno` at commit `62954e819`
- Realm: [`gate0/r/gate0`](../gate0/r/gate0/gate0.gno) (throwaway, local only)
- Script: [`scripts/gate0.sh`](../scripts/gate0.sh)
- Keys: `test1` is gnodev's public development key; `bob` is a throwaway local key. Neither exists on testnet or mainnet.

| # | Claim | Result |
|---|---|---|
| 1 | `Balance()` (realm reads `chain.DeriveStorageDepositAddr(self)` through `banker.NewReadonlyBanker()`) equals `deposit` from `vm/qstorage`, to the ugnot | PASS: 702900 = 702900 |
| 2 | After a write, the balance rises by exactly the `fee_delta` in that transaction's `StorageDepositEvent` | PASS: +106600 = 106600 |
| 3 | Inside the message that writes, the balance has not moved yet; in the next message it has | PASS: before = after = 702900 inside `Write`; 809500 in the next query |
| 4 | A writes, B deletes, **B receives A's deposit** | PASS: B's bank change = refund (104100) - gas fee (1000000); A's change = 0 |

## Something we learned: the refund is not the charge

The write locked **1066 bytes / 106600 ugnot**. Deleting the same item freed only
**1041 bytes / 104100 ugnot**. The difference (2500 ugnot) is tree and realm bookkeeping
that the write created and the delete did not remove. So "what the author paid"
and "what the deleter gets back" are different numbers. The package records the
first one, the charge, because that is what the author is owed. We will measure this
drift on the real realm (TESTREPORT section F) and publish it.

## Full output

```
test1 (A) = g1jg8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf5
bob   (B) = g19qwpf4ew4f9hj94xrvqk2342c042x2cq7wd5ye

## 1. Balance() equals vm/qstorage deposit
PASS  Balance() == qstorage deposit (702900 = 702900)

## 2 + 3. A writes; fee_delta matches; balance unchanged inside the message
("1" string)


OK!
GAS WANTED: 20000000
GAS USED:   3642287
HEIGHT:     3
STORAGE DELTA:  1066 bytes
STORAGE FEE:    106600ugnot
TOTAL TX COST:  1106600ugnot
EVENTS:     [{"type":"Write","attrs":[{"key":"id","value":"1"},{"key":"before","value":"702900"},{"key":"after","value":"702900"}],"pkg_path":"gno.land/r/empties/gate0"},{"bytes_delta":1066,"fee_delta":{"denom":"ugnot","amount":106600},"pkg_path":"gno.land/r/empties/gate0"}]
INFO:       
TX HASH:    0nvm8ZieToYEvcCzBEp8BR4s0OwPpz9WPy3jS36/Aog=
PASS  in-message: balance after write == before write (702900 = 702900)
PASS  next message: Balance() - previous == fee_delta (106600 = 106600)
PASS  Balance() == qstorage deposit after write (809500 = 809500)

## 4. B deletes A's item and receives A's deposit



OK!
GAS WANTED: 20000000
GAS USED:   3551337
HEIGHT:     5
STORAGE DELTA:  -1041 bytes
STORAGE REFUND: 104100ugnot
TOTAL TX COST:  895900ugnot
EVENTS:     [{"type":"Delete","attrs":[{"key":"id","value":"1"},{"key":"before","value":"809500"}],"pkg_path":"gno.land/r/empties/gate0"},{"bytes_delta":-1041,"fee_refund":{"denom":"ugnot","amount":104100},"pkg_path":"gno.land/r/empties/gate0","refund_withheld":false}]
INFO:       
TX HASH:    +WI7gZIuOleyM3/LkUhSxE8/klqN2SrCVpn7H8rBbbw=
A (paid the deposit) bank change: 0 ugnot
B (deleted)          bank change: -895900 ugnot (gas fee paid: 1000000)
PASS  B's change == refund - gas fee (-895900 = -895900)
PASS  A got nothing back (0 = 0)
PASS  Balance() == qstorage deposit after delete (705400 = 705400)

GATE 0: ALL PASS
```

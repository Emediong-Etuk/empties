#!/usr/bin/env bash
# Gate 0: prove a realm can read its own storage deposit account, on a LOCAL
# gnodev chain (chain id "dev"). Uses only gnodev's public test1 dev key and a
# throwaway local key. Never points at testnet or mainnet.
#
# Usage: GNOKEY=gnokey HOME_KEYS=<dir with test1 and bob> scripts/gate0.sh
# gnodev must be running with gate0/r/gate0 loaded and bob premined.
set -euo pipefail
G=${GNOKEY:-gnokey}; R=${REMOTE:-tcp://127.0.0.1:26657}; H=${HOME_KEYS:?}
P=gno.land/r/empties/gate0
FEE=1000000
A=$($G list -home "$H" | sed -n 's/.*test1 (local) - addr: \([^ ]*\).*/\1/p')
B=$($G list -home "$H" | sed -n 's/.*bob (local) - addr: \([^ ]*\).*/\1/p')
fail=0
check() { if [ "$2" = "$3" ]; then echo "PASS  $1 ($2 = $3)"; else echo "FAIL  $1 ($2 != $3)"; fail=1; fi; }
bal()     { $G query vm/qeval -data "$P.Balance()" -remote $R | sed -n 's/data: (\([0-9]*\) int64)/\1/p'; }
deposit() { $G query vm/qstorage -data "$P" -remote $R | sed -n 's/.*deposit: \([0-9]*\).*/\1/p'; }
bank()    { $G query "bank/balances/$1" -remote $R | sed -n 's/data: "\([0-9]*\)ugnot"/\1/p'; }
call() { # key func args...
  local key=$1 fn=$2; shift 2
  local args=(); for a in "$@"; do args+=(-args "$a"); done
  echo "" | $G maketx call -pkgpath $P -func "$fn" "${args[@]}" -gas-fee ${FEE}ugnot \
    -gas-wanted 20000000 -max-deposit 1000000ugnot -broadcast -chainid dev -remote $R \
    -insecure-password-stdin -home "$H" "$key" 2>&1 | grep -v "Enter password"
}
attr() { grep -o "\"key\":\"$1\",\"value\":\"[^\"]*\"" | head -1 | sed 's/.*"value":"\([^"]*\)"/\1/'; }

echo "test1 (A) = $A"; echo "bob   (B) = $B"; echo
echo "## 1. Balance() equals vm/qstorage deposit"
b0=$(bal); d0=$(deposit)
check "Balance() == qstorage deposit" "$b0" "$d0"; echo

echo "## 2 + 3. A writes; fee_delta matches; balance unchanged inside the message"
out=$(call test1 Write "Gate 0 note, paid for by test1"); echo "$out"
id=$(echo "$out" | sed -n 's/^("\([0-9]*\)" string)/\1/p')
fee=$(echo "$out" | grep -o '"fee_delta":{"denom":"ugnot","amount":[0-9]*' | grep -o '[0-9]*$')
before=$(echo "$out" | attr before); after=$(echo "$out" | attr after)
b1=$(bal)
check "in-message: balance after write == before write" "$after" "$before"
check "next message: Balance() - previous == fee_delta" "$((b1 - b0))" "$fee"
check "Balance() == qstorage deposit after write" "$b1" "$(deposit)"; echo

echo "## 4. B deletes A's item and receives A's deposit"
a1=$(bank $A); bb1=$(bank $B)
out=$(call bob Delete "$id"); echo "$out"
refund=$(echo "$out" | grep -o '"fee_refund":{"denom":"ugnot","amount":[0-9]*' | grep -o '[0-9]*$')
a2=$(bank $A); bb2=$(bank $B)
echo "A (paid the deposit) bank change: $((a2 - a1)) ugnot"
echo "B (deleted)          bank change: $((bb2 - bb1)) ugnot (gas fee paid: $FEE)"
check "B's change == refund - gas fee" "$((bb2 - bb1))" "$((refund - FEE))"
check "A got nothing back" "$((a2 - a1))" "0"
check "Balance() == qstorage deposit after delete" "$(bal)" "$(deposit)"
echo; [ $fail = 0 ] && echo "GATE 0: ALL PASS" || { echo "GATE 0: FAILED"; exit 1; }

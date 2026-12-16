# Empties

**On Gno.land you lock GNOT to store data, and the refund goes to whoever deletes it, not to you.**
Empties shows you what you have locked, and gives any realm a way to pay the right person back.

> Work in progress for the Gnome Tavern Hackathon. Everything below will be backed by
> mainnet data and committed test output. Nothing here is a demo.

## The problem

It works like a bottle deposit: you pay the deposit when you buy the drink, and whoever
returns the empty gets the cash.

On Gno.land (`gnoland-1`):

1. The VM locks `100ugnot` per byte from the wallet that signs a write.
2. The chain records that deposit per realm, never per user.
3. When bytes are freed, the keeper refunds the signer of the freeing message.
   Realm code cannot see or redirect that refund.

So a wallet that deletes data someone else paid for collects their deposit.
The chain-wide numbers will be reproduced by `scripts/chain-scan.mjs` and committed to
`evidence/chain-scan.json` with the block height they were measured at.

## What Empties is

- **Statement**: paste a `g1…` address, see every GNOT it has locked, realm by realm.
- **`p/…/empties`**: a Gno package that records who paid for each entry and exactly what the
  chain charged them, so nobody else can delete it without paying them back.
- **`r/…/empties`**: The Wall, a live public board built on the package.

## Licence

MIT. See [LICENSE](LICENSE).

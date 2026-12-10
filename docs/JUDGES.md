# For judges — a three-minute tour

RoundTab is a shared tab for a group, on Gno.land: everyone logs what they paid, the
realm derives who owes whom, and each debt is settled with a real GNOT transfer that
never passes through a pot. This page maps what we claim to where you can check it.

## Open these first

| | |
| --- | --- |
| The live realm (v2) | https://onyx.testnets.gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v2 |
| A tab with four members, real settlements and a voided expense | https://onyx.testnets.gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v2:tab/1 |
| Its receipt | https://onyx.testnets.gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v2:tab/1/receipt |
| A tab that is settled and closed | https://onyx.testnets.gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v2:tab/2 |
| 2-minute demo | [docs/demo.mp4](demo.mp4) |
| 84-second walkthrough of corrections | [docs/demo-v2.mp4](demo-v2.mp4) |

Every link above is the realm rendering itself in gnoweb. There is no frontend to
deploy and no database behind it.

## The four criteria, and where each one is

| Criterion | Claim | Where to check it |
| --- | --- | --- |
| **Technical quality (40%)** | Balances are derived from the record, never stored; the settle-up plan clears every debt in at most n-1 transfers; there is no edit and no delete, so history cannot be quietly rewritten; the realm never holds funds | `balances.gno`, `ledger.gno`, `void_test.gno`, `roundtab_property_test.gno`; `bash scripts/verify-live.sh` |
| **User appeal (20%)** | One link is the whole app: the ledger, the balances, the settle-up plan and a printable receipt, rendered by the realm. A correction is a visible, attributable event rather than a silent edit | the live tab and receipt above; `render.gno`, `receipt.gno` |
| **Creativity (20%)** | The settlement is the payment — payer to creditor in the same transaction, realm balance zero before and after; corrections are voids appended next to the entry, not rewrites | the `Settle` events on chain (see below); `## Corrections` on live tab #1 |
| **Docs and demo (20%)** | README with architecture, limits, build and verification steps; two videos, one of them on the deployed realm | [README](../README.md), [docs/DESIGN.md](DESIGN.md), [docs/demo.mp4](demo.mp4), [docs/demo-v2.mp4](demo-v2.mp4) |

## Check the claims yourself

```sh
# 1. Tests: 31 cases, including a randomized ledger checked against its
#    invariants after each of 400 random operations.
gno test .

# 2. The deployment: every .gno file here is compared byte for byte with the
#    package stored on chain, then every tab's numbers are fetched through the
#    node's query API and checked against each other. Read-only, no key, no gas.
bash scripts/verify-live.sh
```

The verifier is the part worth spending a minute on: it is a second, independent
reader of the deployment. It asserts that the nets on every tab sum to exactly zero,
that `paid` and `share` both add up to the total spent, that the suggested plan
equals the open balances and never uses more than n-1 transfers, and that the receipt
total matches the tab. On v2 it prints `PASSED`.

A settlement, in one transaction, from the first deployment (carol clearing her
17.25 GNOT share with dave):

```
EVENTS
{from: g12enmu9…hz9gvl  to: g1pw2c9x…8f0w  coins: 17 250 000 ugnot}   // caller → realm
{from: g1pw2c9x…8f0w  to: g1tmaxxd…nfte9t  coins: 17 250 000 ugnot}   // realm → creditor
TX gpDCtCGzaR2iyayzvMK2lWyUy0d+kfh26wR/0KnsCkU= at height 1,667,507
```

## Two deployments, and why

Gno.land realms cannot be upgraded in place, so a change of code is a new package
path: `…/roundtab` is the 2026-12-06 deployment and `…/roundtab/v2` (height
1,756,645, 2026-12-10) is the current one. v2 adds uneven splits, bounded rendering
and corrections. Both are live; the submission points at v2, and
`scripts/verify-live.sh` checks that the repository and v2 are the same code.

## Timeline

- 2026-12-06 — repository created, v1 deployed, four demo accounts, real settlements
- 2026-12-07 — demo video, landing page, 26 tests, first hackathon build
- 2026-12-10 — v2 deployed: uneven splits, corrections (voids), property tests,
  `scripts/verify-live.sh`, 84-second walkthrough

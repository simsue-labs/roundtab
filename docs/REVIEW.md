# Reviewer and judge map

## Gnome Tavern judging criteria → evidence

| criterion | weight | where |
| --- | --- | --- |
| Technical quality (correct, clear code that works as deployed) | 40% | `roundtab.gno` (crossing API), `ledger.gno` (rules), `balances.gno` (derived balances, settle plan, GNOT math), `render.gno` (gnoweb UI). Deployed at `…/roundtab/v3` and checked byte for byte by `scripts/verify-live.sh` (PASSED). |
| User appeal (something people would use or share) | 20% | A tab link is the whole product: no frontend, no backend, no signup. Expenses are voided rather than edited, so the record stays honest; the settle-up plan is at most n-1 transfers, each a link that opens the real payment. |
| Creativity (a fresh take on what can be built on Gno) | 20% | Splitting a bill is the most common money conversation between friends and the record should not live in one person's spreadsheet. The realm is the app; settlement forwards GNOT straight from payer to creditor, so the realm never holds funds. |
| Docs and demo | 20% | `README.md` (what it is, how to run, deployment links), `docs/JUDGES.md` (claim → evidence tour), `docs/demo-v2.mp4` (84 s walkthrough of the live v2 screen), `CHANGELOG.md` (what changed and why, v1→v3). |

## External review (2026-12-10) and our response

A static review of the repository raised two points about the ledger. Both are
addressed here, one with a fix and one with a test that pins the behaviour.

### 1. A participant could leave after settling, and their share vanished — fixed in v3

`leaveTab` refused to let a *payer* leave a tab with history, but a member who
only held a *share* (never paid) could leave once their net was zero.
`Balances()` builds its rows from the current member list, so the departed
member's share disappeared and `paid`/`owed` no longer summed to the tab's
total spend; the settle-up plan then ignored their share.

Fixed: the leave rule now covers participants of every non-void expense. A
member who joined and never took part can still leave. Regression test:
`TestLeaveKeepsParticipantHistory`. Deployed as v3 (height 1,762,579) and
verified against the repository.

### 2. Empty CSV slots could misalign participants and amounts — reviewed, pinned by tests

`splitParticipants` and the amount parser both skip empty fields, so
`"a,,b"` with `"1,2,3"` and `"a,b"` with `"1,"` are rejected by the
"every participant needs exactly one amount" check; that is the safe outcome,
not a silent shift. A trailing comma on **both** sides is an empty slot on both
sides, so the lists still line up by position — that is now pinned by
`TestAddExpenseSplitTrailingComma`, and the two rejection cases are in
`TestAddExpenseSplitRules`.

## What a reviewer can check in a minute

```bash
gno test .                       # all tests, no network
gno run scripts/...              # (not needed — the tests cover the rules)
bash scripts/verify-live.sh      # repo == on-chain, every tab's numbers agree
```

`verify-live.sh` exits 2 with a clear message when `gnokey` is missing, so a
reviewer without the toolchain is told it is an environment problem rather than
seeing every file reported as "differs".

## Known limits, stated

* A Gno.land realm cannot be upgraded in place, so v1, v2 and v3 all remain
  readable; the README says which is current.
* A closed tab cannot be reopened, by design.
* Amounts are GNOT strings with 6 decimals; the parse rejects more precision
  rather than rounding.

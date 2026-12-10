# Changelog

## v3 — 2026-12-11 (height 1,762,579)

Fixed a ledger-integrity defect found by an external static review.

`leaveTab` refused to let a payer leave a tab with history, but a member who had
only a *share* (a participant who never paid) could leave once their net was
zero. `Balances()` builds its rows from the current member list, so that member's
share vanished from the table and `paid`/`owed` no longer added up to the tab's
total spend — a silent reconciliation break, and a settlement plan that ignored
the departed member's share.

The leave rule now covers shares as well as payments: a member with any history
on an open tab cannot leave until the tab closes. Members who joined and never
took part can still leave, which is what the rule is for.

* `ledger.gno`: `leaveTab` checks participants of every non-void expense.
* `roundtab_test.gno`: `TestLeaveKeepsParticipantHistory` reproduces the case
  (participant with a hand-settled balance) and asserts the refusal.
* `scripts/verify-live.sh`: default package path moved to `.../roundtab/v3`.
* Deployed at `gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v3`
  and verified byte-for-byte against this repository (`PASSED`).

## v2 — 2026-12-10 (height 1,756,645)

Uneven splits (`AddExpenseSplit`), bounded rendering, and `VoidExpense`
corrections with a receipt that marks voided rows.

## v1 — 2026-12-06

First deployment: derived balances, n-1 settle-up, real GNOT settlement.

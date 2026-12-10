# Design notes

RoundTab is small on purpose: a ledger, a settlement, and a renderer. These
notes explain the choices a reviewer would otherwise have to reverse out of the
code.

## State

```
Tab
 ├ ID, Name, Creator, CreatedAt, Closed
 ├ Members     []Member    { Addr, Name, JoinedAt }
 ├ Expenses    []Expense   { ID, Payer, Amount, Memo, Participants, Shares, At }
 └ Settlements []Settlement{ From, To, Amount, At }
```

`tabs` is a slice; `Tab.ID` is its position + 1. No map iteration is used
anywhere a rendered order matters, so two renders of the same state are byte
identical.

Why an append-only history instead of a balance map: a balance map has to be
updated in two places per expense (payer, participant) and drifts the first time
one of those updates is skipped. Here a balance is a pure function of the
history, so a wrong balance is a visible bug in one function rather than a
corrupted field. The whole ledger is also what a group wants to see when they
argue about a number.

## Splitting exactly

Two shapes are recorded: an equal split (`AddExpense`) and an explicit amount
per person (`AddExpenseSplit`). Both end in the same `Shares` array, so balances,
settlement and rendering have one code path.

For the equal split, `amount / n` with integer division loses the remainder. Rounding it away makes
the nets stop summing to zero, and "everyone is even" then becomes impossible to
reach. So `equalShares` gives the remainder, one ugnot at a time, to the first
participants in the list:

```
30.000010 GNOT over 3 people -> 10.000004 / 10.000003 / 10.000003
```

The split is deterministic, documented in the UI, and tested with a 10 ugnot
expense over three members.

## Correcting

There is no edit and no delete. A shared ledger gets things wrong, and the
useful trace of a mistake is the mistake itself: an expense that was voided is
still an expense that someone entered, and the correction says who noticed.
So `VoidExpense(expenseID, reason)` appends a `Void{ExpenseID, By, Reason, At}`
to the tab, and every derived value skips voided expenses: `netFor`, `Paid`,
`Owed`, `TotalSpent`, `SuggestedSettlements` and both renders. The expense
keeps its ID, so a void can never shift the numbers of other entries, and an
already voided expense cannot be voided again.

Who may void follows the same reasoning as who may log: the expense's payer or
the tab's creator. A member who is neither cannot alter someone else's entry,
and a closed tab takes no corrections. Voiding moves no coins; if a settlement
was already made against a voided expense, the nets simply flip direction and
the settle-up plan asks for the difference back.

## Settling

A settlement is a payment, not a promise, so `Settle` does three things in one
transaction:

1. checks that the caller is a member, the recipient is a member, and the
   attached `ugnot` is positive and no larger than the caller's own debt,
2. forwards exactly that amount from the realm address to the recipient through
   `banker.BankerTypeRealmSend`,
3. records the settlement, which flips both nets.

Because step 1 rejects overpayment, a caller can never push a creditor into debt
or turn the realm into a wallet. Because the amount is forwarded in step 2 and
not parked, the realm's balance is zero before and after every settlement.

`SuggestedSettlements` is a greedy match of the largest debtor against the
largest creditor. It produces at most `n-1` transfers for `n` non-zero balances
and is stable, because ties break on address. It is a suggestion only: any
transfer inside the caller's debt is accepted, so a group that wants to pay in a
particular shape can.

## Trust boundaries

- **User calls only.** Every mutating function panics unless
  `cur.Previous().IsUserCall()`. A realm that calls RoundTab gets rejected, so
  no contract can log an expense or settle a debt as somebody else.
- **No admin.** There is no owner, no pause, no upgrade function. `CloseTab` is
  available to the creator and only changes the tab's status.
- **Display text is not identity.** Names and memos are cleaned (pipes, angle
  brackets, control characters, length caps) before they reach markdown, and the
  ledger keys everything on addresses. A name cannot impersonate a member in a
  rendered table beyond the text a reader sees next to the address.
- **Amounts are parsed, not trusted.** `ParseAmount` accepts a decimal GNOT
  string with at most six decimals and caps the result at 1,000,000 GNOT, so a
  caller cannot overflow a sum or smuggle a negative.

## Rendering

`Render` is the application: `""` is the tab index, `tab/{id}` is the ledger,
`tab/{id}/receipt` is the tavern receipt. Links are built from
`unsafe.CurrentRealm().PkgPath()`, so the same code renders correct links
wherever it is deployed — the address namespace, a named namespace, or a local
`gnodev` chain.

## Limits and what they protect

| Limit | Value | Why |
| --- | --- | --- |
| Members per tab | 50 | balance table stays renderable in one call |
| Expenses per tab | 500 | `members × expenses` stays bounded |
| Name / memo | 48 / 140 bytes | one line in a table, no layout break |
| Single amount | 1,000,000 GNOT | int64 sums cannot overflow |

## Testing approach

The crossing functions are a thin shell: check the caller, parse arguments,
delegate. The rules live in `ledger.gno` as plain functions over state, so each
rule is tested directly, including every panic path. The shell itself is covered
end to end (`CreateTab` → `JoinTab` → `AddExpense` → `Settle` → `CloseTab`),
with real coins moved through the banker in the test chain.

Two more layers sit on top of the case tests:

- **Invariants over random ledgers** (`roundtab_property_test.gno`). A fixed
  pseudo-random sequence applies 400 mixes of equal splits, uneven splits,
  partial settlements and voids to one tab; after every step the test checks
  that shares sum to their expense, nets sum to zero, paid and owed add up to
  the total spent, the settle-up plan clears every balance in at most `n-1`
  transfers, and the tab and receipt still render. The generator is a small
  LCG with a fixed seed, so a failure is reproducible from the step number.
- **The live deployment** (`scripts/verify-live.sh`). The same invariants are
  checked against the state on Onyx, through the node's query API, together
  with a byte comparison of every file here against the package on chain.

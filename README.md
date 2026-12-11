# RoundTab 🍺

**One tab. Split fairly. Settled on chain.**

RoundTab is an on-chain tab for a group: a shared bar tab, a trip, a dinner, a
flat's shared costs. Everyone logs what they paid, the realm derives who owes
whom from that record, and each debt is cleared with a real GNOT transfer that
goes from the payer straight to the creditor in the same transaction.

The realm is the app. Open a tab link in gnoweb and you get the ledger, the
balances and the settle-up plan, rendered by the realm itself.

- **Live on the Onyx testnet (v3, current):** [open the realm](https://onyx.testnets.gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v3) · [tab #1, four members, a voided expense, one real settlement](https://onyx.testnets.gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v3:tab/1) · [closed tab #2](https://onyx.testnets.gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v3:tab/2) · [receipt](https://onyx.testnets.gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v3:tab/1/receipt)
- **Previous deployments:** [v2](https://onyx.testnets.gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v2) (2026-12-10) and [v1](https://onyx.testnets.gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab) — a Gno.land realm cannot be upgraded in place, so each fix ships as a new path.
- **First deployment (v1, 2026-12-06):** [roundtab](https://onyx.testnets.gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab) — kept live because a Gno.land realm cannot be upgraded in place; v2 adds uneven splits, bounded rendering and corrections.
- **Demo video (2 min):** [docs/demo.mp4](docs/demo.mp4) · **v2 in 84 seconds:** [docs/demo-v2.mp4](docs/demo-v2.mp4) · **v3 in 59 seconds:** [docs/demo-v3.mp4](docs/demo-v3.mp4) ([direct](https://simsue-labs.github.io/roundtab/demo-v3.mp4)) — captioned, and every number in it is what the live v3 pages rendered at capture time · **Landing page:** https://simsue-labs.github.io/roundtab/
- **Built for:** Gnome Tavern Hackathon (Gno.land), December 2026
- **Judging this?** [docs/JUDGES.md](docs/JUDGES.md) maps each claim to the file or live page that proves it.

![RoundTab tab page](docs/img/tab.png)

---

## Why

Splitting a bill is the most common money conversation between friends, and it
is exactly the kind of record that should not live in one person's spreadsheet
or one app's database. On Gno.land a realm can hold the shared record publicly:

- the **payer and the split are recorded once**, by anyone in the group,
- **balances are derived**, never typed in — there is no number to argue with,
- the **settlement is the payment**: no IOUs, no screenshots of a bank transfer,
- the ledger is **readable by anyone** and the code is the same code that runs.

RoundTab is deliberately not a wallet and not a bank. It never holds funds
beyond the transaction that carries them.

## What it does

| Action | Who | What happens |
| --- | --- | --- |
| `CreateTab(name, displayName)` | anyone | Opens a tab; the creator is member #1. |
| `JoinTab(tabID, displayName)` | anyone | Joins an open tab under a display name. |
| `AddExpense(tabID, payer, amountGNOT, memo, participants)` | any member | Records a shared cost and splits it equally (in ugnot, remainder to the first participants). Empty participant list = everyone on the tab. |
| `AddExpenseSplit(tabID, payer, memo, participants, amounts)` | any member | Records a cost that was not shared evenly: one amount per participant, in GNOT. |
| `VoidExpense(tabID, expenseID, reason)` | the expense's payer, or the tab creator | Marks a mistake as void without erasing it. The entry stays on the record, out of every balance, and the reason is kept with the correction. |
| `Settle(tabID, to)` + coins attached | any member who owes | Forwards the attached ugnot to the creditor and records the payment. |
| `CloseTab(tabID)` | creator | Closes the tab once every balance is exactly zero. |
| `Render(path)` | reader | `""` → tab index, `tab/{id}` → ledger page. |

Read-only helpers: `TabCount`, `TabOpen`, `MemberCount`, `ExpenseCount`,
`VoidCount`, `ExpenseVoided`, `TotalSpent`, `Balances`, `NetBalance`,
`SuggestedSettlements`.

### Corrections without rewriting history

A shared ledger is wrong at least once per trip: a bill logged twice, a taxi
entered as 120 instead of 12, a dinner that was cancelled. The obvious fix —
editing the row — destroys exactly the property the ledger exists for, because
anyone can then argue about what the record used to say.

So RoundTab has no edit and no delete. A wrong expense is **voided**: the
expense keeps its ID, amount, split, payer and timestamp, a `Void` record is
appended with who voided it, when, and why, and every derived number — paid,
share, net, total spent, settle-up plan — simply skips the voided entry. The
page shows the voided line struck through, under `## Corrections`; the receipt
prints it with `VOID` and leaves it out of the total. Only the expense's payer
or the tab's creator can void, and a void that is itself a mistake is visible
as such: the record shows both entries. Initiated by `VoidExpense`, tested in
`void_test.gno`, exercised on the live deployment (tab #1, expense #3) and
walked through in [docs/demo-v2.mp4](docs/demo-v2.mp4):

![A voided expense and its correction on the live tab](docs/img/corrections.png)

### The settle-up plan

Balances are computed from the whole record and always sum to zero, so the
debt graph can be cleared with at most `n-1` transfers. `SuggestedSettlements`
greedily matches the largest debtor with the largest creditor, which keeps the
list short and stable (ties break by address so two renders of the same state
are identical). The plan is a suggestion: any transfer that reduces the
caller's own debt is accepted, so a group can also settle in the shape that
suits them.

## How it is put together

```
roundtab.gno     crossing API: user-call check, caller, attached coins, argument parsing
ledger.gno       the rules as plain functions over state (unit-testable, no realm)
balances.gno     derived balances, settle-up plan, GNOT parsing/formatting
render.gno       the gnoweb UI (markdown tables, action links)
api.gno          read-only accessors for other realms and indexers
state.gno        types, limits, the realm's storage
receipt.gno      the printed tab as a monospace card
errors.gno       sentinel errors for argument problems
roundtab_test.gno     realm calls, splits, coin movement, rendering (28 tests)
void_test.gno         corrections: who may void, and what a void changes (3 tests)
roundtab_property_test.gno  invariants under random ledgers (2 tests, 900 cases)
```

Two design decisions worth naming:

- **No custody.** `Settle` is the only function that moves coins. It checks the
  debt, forwards exactly that amount from the realm to the creditor with the
  chain banker, and records it. The realm's balance is zero before and after.
- **User calls only.** Every mutating function panics unless
  `cur.Previous().IsUserCall()`. An intermediary realm cannot call RoundTab on
  someone else's behalf and inherit their identity.

## Use it

### In gnoweb

1. Open the realm and press **Start a new tab** (or call `CreateTab`).
2. Share the tab link — `…/roundtab:tab/1`. Everyone joins with a name.
3. Any member logs a cost: who paid, how much, for what, and who shared it.
4. The tab page shows each member's paid/share/net position and the payments
   that clear the tab. Each line has a **pay** link that opens `Settle`.
5. The creator closes the tab once everyone is even.

### With `gnokey`

```sh
# open a tab
gnokey maketx call -pkgpath gno.land/r/<your-addr>/roundtab -func CreateTab \
  -args "Friday night" -args "alice" -gas-fee 1000000ugnot -gas-wanted 2000000 \
  -broadcast -chainid onyx-1 -remote https://rpc.latest.testnets.gno.land:443 alice

# join it
gnokey maketx call -pkgpath gno.land/r/<your-addr>/roundtab -func JoinTab \
  -args 1 -args "bob" ... bob

# alice paid 30 GNOT for the whole table
gnokey maketx call -pkgpath gno.land/r/<your-addr>/roundtab -func AddExpense \
  -args 1 -args "$ALICE" -args "30" -args "first round" -args "" ... alice

# bob clears his 10 GNOT share
gnokey maketx call -pkgpath gno.land/r/<your-addr>/roundtab -func Settle \
  -args 1 -args "$ALICE" -send 10000000ugnot ... bob
```

Amounts are decimal GNOT strings (`"30"`, `"12.5"`, `"0.000001"`); the realm
stores ugnot. Only one coin denomination is accepted: `ugnot`.

## Build and test

The realm targets Gno `0.9` language and runs on `gnolang/gno v1.8.1`.

```sh
# prebuilt binaries, no Go toolchain needed
for b in gno gnokey gnodev gnoweb; do
  curl -sSL -o $b https://github.com/gnolang/gno/releases/download/v1.8.1/${b}_linux_amd64
  chmod +x $b
done

# GNOROOT must point at a gnolang/gno v1.8.1 checkout for the stdlib sources
export GNOROOT=/path/to/gno
./gno test .        # 33 tests
./gno fmt .
```

The suite is in four files: `roundtab_test.gno` (realm calls, splits, coin
movement, splitting arithmetic, rendering), `void_test.gno` (correction rules
and their effect on every derived number), `roundtab_property_test.gno` (400
random expenses, voids and settlements checked against the ledger's invariants
after every step, plus 500 split-arithmetic cases), and `receipt`/render cases
inside the first file.

### Verify the live deployment yourself

`scripts/verify-live.sh` checks the deployment without trusting the page it
renders: it compares every `.gno` file in this repository byte for byte with
the package stored on Onyx (that is what "the code is the code that runs"
means here), fetches every tab and receipt through the node's own query API,
and then checks the numbers the realm prints against each other — nets sum to
exactly zero, paid and share both add up to the total spent, the settle-up plan
matches the open balances and never uses more than `n-1` transfers, and the
receipt total matches the tab total.

```sh
bash scripts/verify-live.sh       # read-only; needs gnokey, no key, no gas
```

`gnokey` comes from a Gno build (`git clone https://github.com/gnolang/gno &&
cd gno && make install`). If it is not on PATH the script says so and exits
with code 2 instead of reporting a mismatch, so a missing toolchain never looks
like a failed deployment.

(A clone keeps the executable bit, so `./scripts/verify-live.sh` works there too.)

Its current output on **v3** (checked 2026-12-11) ends with `PASSED: the deployment matches
this repository and every tab's numbers agree.` The check is byte-level: every `.gno` file here
is compared with the package stored on Onyx, so "the code is the code that runs" is verified
rather than asserted.

Local chain with the realm auto-loaded and four funded accounts:

```sh
./gnodev local . -no-examples \
  -add-account alice=100000000000 -add-account bob=100000000000 \
  -add-account carol=100000000000 -add-account dave=100000000000
# gnoweb: http://127.0.0.1:8888/r/gno.land/r/simsue/roundtab (whatever path gnomod declares)
```

## Live deployment

| | |
| --- | --- |
| Realm (v3, current) | `gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v3` — deployed 2026-12-11 02:35 KST, height 1,762,579, tx `x31YrLogTUFux2iD1GhaAtHo9/q480YBor7A+DxSxlY=` |
| gnoweb | https://onyx.testnets.gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v3 |
| Tab #1 (open, holds a voided expense) | https://onyx.testnets.gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v3:tab/1 |
| Receipt | https://onyx.testnets.gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v3:tab/1/receipt |
| First deployment (v1) | `…/roundtab` — the 2026-12-06 deployment, still live and readable |

A real settlement on that deployment, in one transaction — the caller's coins
land in the realm and leave it again in the same call:

```
EVENTS
{from: g12enmu9…hz9gvl  to: g1pw2c9x…8f0w  coins: 17 250 000 ugnot}   // caller → realm
{from: g1pw2c9x…8f0w  to: g1tmaxxd…nfte9t  coins: 17 250 000 ugnot}   // realm → creditor
TX gpDCtCGzaR2iyayzvMK2lWyUy0d+kfh26wR/0KnsCkU= at height 1667507 — carol settling her 17.25 GNOT share with dave on tab #1
```

The deployment lives under the deployer's address namespace, which is the one
namespace every account can publish to without registering a name. `Render`
reads its own path from the realm frame, so links are correct wherever the
code is deployed; to deploy under another namespace, change `module` in
`gnomod.toml` and the `-pkgpath` flag together.

```sh
# package only: no test files, no docs
mkdir -p /tmp/roundtab_pkg && cp gnomod.toml *.gno /tmp/roundtab_pkg/
rm -f /tmp/roundtab_pkg/*_test.gno

gnokey maketx addpkg -pkgpath gno.land/r/<your-addr>/roundtab -pkgdir /tmp/roundtab_pkg \
  -gas-fee 1000000ugnot -gas-wanted 200000000 \
  -broadcast -chainid onyx-1 -remote https://rpc.latest.testnets.gno.land:443 <your-key>
```

`scripts/deploy.sh` and `scripts/seed-demo.sh` wrap this for a fresh deployment
and a scripted demo tab. The realm has no admin, no upgrade hook and no pause
switch: state is the ledger, and a change of code is a new deployment at a new
path.

## Limits

- One denomination (`ugnot`), at most 50 members and 500 expenses per tab.
- Splits are equal or explicitly per person; there is no percentage or weight
  based split.
- Corrections are voids, not edits: an entry is never rewritten, so a group
  fixes a mistake by appending the correction (and, once coins have moved
  against a voided expense, the settle-up plan simply flips direction for the
  difference).
- Names and memos are capped and cleaned so they cannot break the rendered
  table; they are display text, not identity. Addresses are identity.
- Testnet only for now. The code uses nothing testnet-specific.

## Timeline

| When | What |
| ---- | ---- |
| 2026-12-06 | Repository created; v1 deployed to Onyx (tab #1 already carries four members and real settlements) |
| 2026-12-07 | Demo video, landing page, 26 tests, first hackathon build |
| 2026-12-10 | v2 deployed: uneven splits, bounded rendering, corrections; property tests and the live verifier added |

## Screenshots

| | |
| --- | --- |
| ![index](docs/img/home.png) | ![balances](docs/img/paid.png) |
| ![receipt](docs/img/receipt.png) | ![closed](docs/img/closed.png) |
| ![tab v2, with a voided expense](docs/img/tab_v2.png) | ![corrections](docs/img/corrections.png) |

The first four screenshots are from the December 6 deployment; the last two are
the v2 deployment in gnoweb's current UI.

## License

MIT

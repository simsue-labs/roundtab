package roundtab

import (
	"testing"
	"time"

	"gno.land/p/nt/testutils/v0"
)

// This file tests the invariants of the ledger rather than single cases. A
// deterministic pseudo-random sequence of expenses and settlements is applied
// to one tab, and after every step the whole state is checked against the
// properties the realm promises to its readers. Deterministic on purpose: the
// generator is a small LCG, so a failing step is reproducible from its seed
// alone and the test needs no clock or chain state.

var (
	propAlice = testutils.TestAddress("prop-alice")
	propBob   = testutils.TestAddress("prop-bob")
	propCarol = testutils.TestAddress("prop-carol")
	propDave  = testutils.TestAddress("prop-dave")
)

// lcg is a 64-bit linear congruential generator (the constants are Knuth's
// MMIX values). It is here instead of math/rand so the sequence is fixed by
// the seed in this file and never changes with a toolchain upgrade.
type lcg struct{ state uint64 }

func (g *lcg) next() uint64 {
	g.state = g.state*6364136223846793005 + 1442695040888963407
	return g.state
}

// intn returns a value in [0, n).
func (g *lcg) intn(n int) int {
	if n <= 0 {
		return 0
	}
	return int(g.next() % uint64(n))
}

// amount returns a value in [lo, hi] for small realistic tab amounts.
func (g *lcg) amount(lo, hi int64) int64 {
	return lo + int64(g.next()%uint64(hi-lo+1))
}

// propTab builds a four member tab and registers it, so the test drives the
// same public read functions (Balances, SuggestedSettlements, Render) a
// reader of the realm uses.
func propTab() *Tab {
	t := &Tab{Name: "property", Creator: propAlice, CreatedAt: time.Time{}}
	t.Members = []Member{
		{Addr: propAlice, Name: "alice"},
		{Addr: propBob, Name: "bob"},
		{Addr: propCarol, Name: "carol"},
		{Addr: propDave, Name: "dave"},
	}
	t.ID = len(tabs) + 1
	tabs = append(tabs, t)
	return t
}

func propMembers() []address {
	return []address{propAlice, propBob, propCarol, propDave}
}

// checkInvariants asserts everything a reader of the realm is promised.
func checkInvariants(t *testing.T, tab *Tab, step int) {
	t.Helper()

	// 1. Every expense is internally consistent: one share per participant
	// and shares that sum back to the amount, never more and never less.
	var spent int64
	for _, e := range tab.Expenses {
		if e.Amount <= 0 {
			t.Fatalf("step %d: expense %d has non-positive amount %d", step, e.ID, e.Amount)
		}
		if len(e.Participants) != len(e.Shares) || len(e.Shares) == 0 {
			t.Fatalf("step %d: expense %d has %d participants and %d shares", step, e.ID, len(e.Participants), len(e.Shares))
		}
		var sum int64
		for _, share := range e.Shares {
			if share < 0 {
				t.Fatalf("step %d: expense %d has a negative share %d", step, e.ID, share)
			}
			sum += share
		}
		if sum != e.Amount {
			t.Fatalf("step %d: expense %d shares sum to %d, want %d", step, e.ID, sum, e.Amount)
		}
		if isVoided(tab, e.ID) {
			continue
		}
		spent += e.Amount
	}

	// 2. The nets are signed balances of a closed system: they sum to zero,
	// whatever mix of expenses and settlements produced them.
	nets := netBalances(tab)
	var netSum int64
	nonzero := 0
	for _, net := range nets {
		netSum += net
		if net != 0 {
			nonzero++
		}
	}
	if netSum != 0 {
		t.Fatalf("step %d: nets sum to %d, want 0", step, netSum)
	}

	// 3. The table a reader sees agrees with the record: paid and owed both
	// add up to the total spent, and paid - owed + settlements is the net.
	rows := Balances(tab.ID)
	var paid, owed int64
	for _, row := range rows {
		paid += row.Paid
		owed += row.Owed
	}
	if paid != spent {
		t.Fatalf("step %d: paid %d, want total spent %d", step, paid, spent)
	}
	if owed != spent {
		t.Fatalf("step %d: owed %d, want total spent %d", step, owed, spent)
	}
	for i := range rows {
		if rows[i].Net != nets[i] {
			t.Fatalf("step %d: row %d net %d disagrees with netFor %d", step, i, rows[i].Net, nets[i])
		}
	}

	// 4. The settle-up plan clears every balance exactly, and never takes more
	// than n-1 transfers because every transfer zeroes out at least one side.
	plan := SuggestedSettlements(tab.ID)
	remaining := make(map[address]int64, len(nets))
	for i := range rows {
		remaining[rows[i].Addr] = nets[i]
	}
	for _, pay := range plan {
		if pay.Amount <= 0 {
			t.Fatalf("step %d: settle-up plan contains a non-positive transfer %d", step, pay.Amount)
		}
		remaining[pay.From] += pay.Amount
		remaining[pay.To] -= pay.Amount
	}
	for addr, left := range remaining {
		if left != 0 {
			t.Fatalf("step %d: settle-up plan leaves %s with %d", step, addr, left)
		}
	}
	if len(plan) > nonzero {
		t.Fatalf("step %d: plan uses %d transfers for %d non-zero balances", step, len(plan), nonzero)
	}

	// 5. Given the state, the rendered tab is non-empty and the receipt page
	// can be produced at any point in the tab's life. Rendering is the slow
	// part, so it is sampled every few steps rather than every step.
	if step%50 != 0 {
		return
	}
	if home := Render("tab/" + itoa(tab.ID)); home == "" {
		t.Fatalf("step %d: tab renders empty", step)
	} else if !contains(home, "Who owes what") {
		t.Fatalf("step %d: tab render has no balance table", step)
	}
	if receipt := Render("tab/" + itoa(tab.ID) + "/receipt"); receipt == "" {
		t.Fatalf("step %d: receipt renders empty", step)
	}
}

// TestPropertyLedgerInvariants drives a tab through 400 random operations.
func TestPropertyLedgerInvariants(t *testing.T) {
	base := len(tabs)
	defer func() { tabs = tabs[:base] }()
	tab := propTab()
	members := propMembers()
	gen := &lcg{state: 0x5eed}
	now := time.Time{}

	for step := 1; step <= 400; step++ {
		switch op := gen.intn(10); {
		case op < 5: // an evenly split expense paid by a random member
			payer := members[gen.intn(len(members))]
			var parts []address
			if gen.intn(3) == 0 {
				// nobody named: everyone on the tab shares it
				parts = nil
			} else {
				for _, m := range members {
					if m != payer && gen.intn(2) == 0 {
						parts = append(parts, m)
					}
				}
				if len(parts) == 0 {
					parts = []address{payer}
				}
			}
			addExpense(tab, payer, payer, gen.amount(1, 50_000_000), "round", csvOf(tab, parts), now)
		case op < 8: // an uneven split, the round where one person had the lobster
			payer := members[gen.intn(len(members))]
			parts := []address{members[gen.intn(len(members))]}
			for _, m := range members {
				dupe := false
				for _, seen := range parts {
					if seen == m {
						dupe = true
					}
				}
				if !dupe && gen.intn(2) == 0 {
					parts = append(parts, m)
				}
			}
			amounts := make([]int64, len(parts))
			for i := range amounts {
				amounts[i] = gen.amount(1, 20_000_000)
			}
			addExpenseSplit(tab, payer, payer, "split", csvOf(tab, parts), amountsCSV(amounts), now)
		case op < 9: // a settlement in the shape the plan suggests
			plan := SuggestedSettlements(tab.ID)
			if len(plan) == 0 {
				continue
			}
			pay := plan[gen.intn(len(plan))]
			partial := pay.Amount
			if gen.intn(2) == 0 && partial > 1 {
				partial = gen.amount(1, partial)
			}
			checkSettlement(tab, pay.From, pay.To, partial)
			recordSettlement(tab, pay.From, pay.To, partial, now)
		default: // a correction: void a live expense, the way a typo gets fixed
			var live []int
			for _, e := range tab.Expenses {
				if !isVoided(tab, e.ID) {
					live = append(live, e.ID)
				}
			}
			if len(live) == 0 {
				continue
			}
			voidExpense(tab, tab.Creator, live[gen.intn(len(live))], "correction", now)
		}
		checkInvariants(t, tab, step)
	}

	// After settling the suggested plan in full, the tab can close.
	for _, pay := range SuggestedSettlements(tab.ID) {
		checkSettlement(tab, pay.From, pay.To, pay.Amount)
		recordSettlement(tab, pay.From, pay.To, pay.Amount, time.Time{})
	}
	closeTab(tab, propAlice)
	if !tab.Closed {
		t.Fatal("a fully settled tab should close")
	}
}

// TestPropertyRemainderNeverLeaks checks the split arithmetic across many
// amounts and participant counts: shares always sum to the amount, and the
// difference between any two shares is at most one ugnot.
func TestPropertyRemainderNeverLeaks(t *testing.T) {
	gen := &lcg{state: 0xfeed}
	for i := 0; i < 500; i++ {
		amount := gen.amount(1, 1_000_000)
		n := 1 + gen.intn(20)
		shares := equalShares(amount, n)
		var sum int64
		min, max := shares[0], shares[0]
		for _, share := range shares {
			sum += share
			if share < min {
				min = share
			}
			if share > max {
				max = share
			}
		}
		if sum != amount {
			t.Fatalf("%d ugnot across %d: shares sum to %d", amount, n, sum)
		}
		if max-min > 1 {
			t.Fatalf("%d ugnot across %d: shares range %d..%d", amount, n, min, max)
		}
	}
}

// csvOf renders the participant addresses as the crossing API expects them.
func csvOf(tab *Tab, parts []address) string {
	if parts == nil {
		return ""
	}
	out := ""
	for i, p := range parts {
		if i > 0 {
			out += ","
		}
		out += p.String()
	}
	return out
}

// amountsCSV renders the shares in the same order as csvOf.
func amountsCSV(amounts []int64) string {
	out := ""
	for i, amount := range amounts {
		if i > 0 {
			out += ","
		}
		out += FormatAmount(amount)
	}
	return out
}

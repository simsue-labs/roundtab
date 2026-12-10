package roundtab

import (
	"testing"
	"time"

	"gno.land/p/nt/testutils/v0"
)

var (
	voidAlice = testutils.TestAddress("void-alice")
	voidBob   = testutils.TestAddress("void-bob")
	voidCarol = testutils.TestAddress("void-carol")
)

// voidTab registers a three member tab so the read functions and the renderer
// see it. Tests that use it must restore the length they captured from
// registered() (Gno's testing package has no Cleanup), which dropTabs does.
func voidTab(t *testing.T) (*Tab, int) {
	t.Helper()
	base := len(tabs)
	tab := &Tab{Name: "corrections", Creator: voidAlice, CreatedAt: time.Time{}}
	tab.Members = []Member{
		{Addr: voidAlice, Name: "alice"},
		{Addr: voidBob, Name: "bob"},
		{Addr: voidCarol, Name: "carol"},
	}
	tab.ID = len(tabs) + 1
	tabs = append(tabs, tab)
	return tab, base
}

// dropTabs unregisters the tabs appended after base.
func dropTabs(base int) { tabs = tabs[:base] }

// expectingPanic runs fn and asserts that it panics with a message containing
// want. expectPanic itself is written for use in a defer, so this wraps it.
func expectingPanic(t *testing.T, want string, fn func()) {
	t.Helper()
	func() {
		defer expectPanic(t, want)
		fn()
	}()
}

// TestVoidRules covers who may void an expense and when.
func TestVoidRules(t *testing.T) {
	tab, base := voidTab(t)
	defer dropTabs(base)
	addExpense(tab, voidAlice, voidAlice, 30_000_000, "round", "", time.Time{})
	addExpense(tab, voidBob, voidBob, 6_000_000, "fries", "", time.Time{})

	// A member who neither paid nor created the tab may not void it.
	expectingPanic(t, "only the payer or the tab creator can void this expense", func() {
		voidExpense(tab, voidCarol, 1, "", time.Time{})
	})

	// The payer may void their own expense; the creator may void anyone's.
	voidExpense(tab, voidAlice, 1, "wrong amount", time.Time{})
	voidExpense(tab, voidAlice, 2, "", time.Time{})

	// The second void is refused.
	expectingPanic(t, "expense is already voided", func() {
		voidExpense(tab, voidAlice, 1, "", time.Time{})
	})
	// So is an expense that does not exist.
	expectingPanic(t, "unknown expense id", func() {
		voidExpense(tab, voidAlice, 99, "", time.Time{})
	})

	// Closing the tab stops further corrections.
	tab.Closed = true
	expectingPanic(t, "tab is closed", func() {
		voidExpense(tab, voidAlice, 1, "", time.Time{})
	})
}

// TestVoidChangesBalances checks that a void is left out of every derived
// number: paid, share, net, total spent and the settle-up plan.
func TestVoidChangesBalances(t *testing.T) {
	tab, base := voidTab(t)
	defer dropTabs(base)
	addExpense(tab, voidAlice, voidAlice, 30_000_000, "round", "", time.Time{})

	if got := netFor(tab, voidAlice); got != 20_000_000 {
		t.Fatalf("alice net before void: want 20000000, got %d", got)
	}
	if total := TotalSpent(tab.ID); total != 30_000_000 {
		t.Fatalf("total before void: want 30000000, got %d", total)
	}

	voidExpense(tab, voidAlice, 1, "I typed 30 instead of 3", time.Time{})

	for _, row := range Balances(tab.ID) {
		if row.Paid != 0 || row.Owed != 0 || row.Net != 0 {
			t.Fatalf("%s should be even after the void, got paid=%d owed=%d net=%d", row.Name, row.Paid, row.Owed, row.Net)
		}
	}
	if total := TotalSpent(tab.ID); total != 0 {
		t.Fatalf("total after void: want 0, got %d", total)
	}
	if plan := SuggestedSettlements(tab.ID); len(plan) != 0 {
		t.Fatalf("no transfers should be needed after the void, got %d", len(plan))
	}
	if !ExpenseVoided(tab.ID, 1) || VoidCount(tab.ID) != 1 {
		t.Fatalf("accessors should report the void: voided=%v count=%d", ExpenseVoided(tab.ID, 1), VoidCount(tab.ID))
	}

	// The tab can still be closed: a voided tab with no other entries is even.
	closeTab(tab, voidAlice)
	if !tab.Closed {
		t.Fatal("a tab whose only expense was voided should close")
	}
}

// TestVoidKeepsTheRecord checks the property the feature exists for: the
// expense itself is still there, and the page shows both the entry and the
// correction.
func TestVoidKeepsTheRecord(t *testing.T) {
	tab, base := voidTab(t)
	defer dropTabs(base)
	addExpense(tab, voidAlice, voidAlice, 30_000_000, "round of pints", "", time.Time{})
	addExpense(tab, voidBob, voidBob, 9_000_000, "fries", "", time.Time{})
	voidExpense(tab, voidAlice, 1, "duplicate of #3", time.Time{})

	if len(tab.Expenses) != 2 {
		t.Fatalf("voiding must not remove the expense, %d expenses left", len(tab.Expenses))
	}
	if tab.Expenses[0].Amount != 30_000_000 || tab.Expenses[0].Memo != "round of pints" {
		t.Fatalf("the voided expense was altered: %+v", tab.Expenses[0])
	}

	page := Render("tab/" + itoa(tab.ID))
	for _, want := range []string{"round of pints _(voided)_", "## Corrections", "expense #1 voided by alice — duplicate of #3", "Void a mistaken expense"} {
		if !contains(page, want) {
			t.Fatalf("tab page is missing %q", want)
		}
	}
	// The live expense still counts, and the voided one does not.
	if total := TotalSpent(tab.ID); total != 9_000_000 {
		t.Fatalf("total spent should be only the live expense, got %d", total)
	}

	receipt := Render("tab/" + itoa(tab.ID) + "/receipt")
	for _, want := range []string{"VOID", "VOID rows are not in the total"} {
		if !contains(receipt, want) {
			t.Fatalf("receipt is missing %q", want)
		}
	}
}

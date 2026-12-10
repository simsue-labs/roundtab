package roundtab

import (
	"chain"
	"chain/banker"
	"testing"
	"time"

	"gno.land/p/nt/testutils/v0"
)

var (
	alice = testutils.TestAddress("alice")
	bob   = testutils.TestAddress("bob")
	carol = testutils.TestAddress("carol")
	dave  = testutils.TestAddress("dave")
)

// The testing SetRealm applies to the frame that calls it, so every test signs
// its calls by setting the realm inline in its own frame.

// fund gives addr spendable ugnot in the test chain.
func fund(addr address, amount int64) {
	testing.IssueCoins(addr, chain.Coins{{Denom, amount}})
}

// sendToRealm moves amount of ugnot from addr into the realm and sets the
// origin send, as a wallet attaching coins to a call does.
func sendToRealm(cur realm, addr address, amount int64) {
	fund(addr, amount)
	testing.SetRealm(testing.NewUserRealm(addr))
	coins := chain.Coins{{Denom, amount}}
	banker.NewBanker(banker.BankerTypeRealmSend, cur).SendCoins(
		addr,
		chain.PackageAddress("gno.land/r/simsue/roundtab"),
		coins,
	)
	testing.SetOriginSend(coins)
}

func TestCreateAndJoin(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	id := CreateTab(cross(cur), "Friday night", "alice")
	if id != 1 {
		t.Fatalf("want tab id 1, got %d", id)
	}
	if TabCount() != 1 {
		t.Fatalf("want 1 tab, got %d", TabCount())
	}
	tab := getTab(id)
	if tab.Name != "Friday night" || tab.Creator != alice || tab.Closed {
		t.Fatalf("tab not stored as created: name=%q creator=%s closed=%v", tab.Name, tab.Creator, tab.Closed)
	}
	if len(tab.Members) != 1 || tab.Members[0].Name != "alice" || tab.Members[0].Addr != alice {
		t.Fatalf("creator should be the first member: %+v", tab.Members[0])
	}

	testing.SetRealm(testing.NewUserRealm(bob))
	JoinTab(cross(cur), id, "bob")
	if len(getTab(id).Members) != 2 {
		t.Fatal("bob should have joined")
	}

	testing.SetRealm(testing.NewUserRealm(bob))
	SetDisplayName(cross(cur), id, "Bobby")
	if nameOf(getTab(id), bob) != "Bobby" {
		t.Fatal("display name not updated")
	}
}

func TestAddExpenseEqualSplit(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	id := CreateTab(cross(cur), "split", "alice")
	testing.SetRealm(testing.NewUserRealm(bob))
	JoinTab(cross(cur), id, "bob")
	testing.SetRealm(testing.NewUserRealm(alice))
	expID := AddExpense(cross(cur), id, alice.String(), "30", "first round", "")
	if expID != 1 {
		t.Fatalf("want expense id 1, got %d", expID)
	}
	tab := getTab(id)
	if tab.Expenses[0].Amount != 30_000_000 {
		t.Fatalf("amount not parsed: %d", tab.Expenses[0].Amount)
	}
	var sum int64
	for _, s := range tab.Expenses[0].Shares {
		sum += s
	}
	if sum != 30_000_000 {
		t.Fatalf("shares must sum to the amount, got %d", sum)
	}
	if got := NetBalance(id, alice); got != 15_000_000 {
		t.Fatalf("alice net: want +15 GNOT, got %d", got)
	}
	if got := NetBalance(id, bob); got != -15_000_000 {
		t.Fatalf("bob net: want -15 GNOT, got %d", got)
	}
}

func TestAddExpenseSubset(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	id := CreateTab(cross(cur), "subset", "alice")
	testing.SetRealm(testing.NewUserRealm(bob))
	JoinTab(cross(cur), id, "bob")
	testing.SetRealm(testing.NewUserRealm(carol))
	JoinTab(cross(cur), id, "carol")

	testing.SetRealm(testing.NewUserRealm(bob))
	AddExpense(cross(cur), id, bob.String(), "10", "bob and carol", bob.String()+","+carol.String())

	if got := NetBalance(id, alice); got != 0 {
		t.Fatalf("alice was not in the split, net should be 0: %d", got)
	}
	if got := NetBalance(id, bob); got != 5_000_000 {
		t.Fatalf("bob net: want +5, got %d", got)
	}
	if got := NetBalance(id, carol); got != -5_000_000 {
		t.Fatalf("carol net: want -5, got %d", got)
	}
}

func TestSuggestedSettlements(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	id := CreateTab(cross(cur), "plan", "alice")
	testing.SetRealm(testing.NewUserRealm(bob))
	JoinTab(cross(cur), id, "bob")
	testing.SetRealm(testing.NewUserRealm(carol))
	JoinTab(cross(cur), id, "carol")

	testing.SetRealm(testing.NewUserRealm(alice))
	AddExpense(cross(cur), id, alice.String(), "30", "dinner", "")

	plan := SuggestedSettlements(id)
	if len(plan) != 2 {
		t.Fatalf("two debtors, one creditor: want 2 transfers, got %d", len(plan))
	}
	var sum int64
	for _, p := range plan {
		if p.To != alice {
			t.Fatalf("every payment should go to alice, got %s", p.To)
		}
		sum += p.Amount
	}
	if sum != 20_000_000 {
		t.Fatalf("transfers should cover alice's credit, got %d", sum)
	}
}

func TestFullCycleSettlesAndCloses(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	id := CreateTab(cross(cur), "cycle", "alice")
	testing.SetRealm(testing.NewUserRealm(bob))
	JoinTab(cross(cur), id, "bob")
	testing.SetRealm(testing.NewUserRealm(carol))
	JoinTab(cross(cur), id, "carol")

	testing.SetRealm(testing.NewUserRealm(alice))
	AddExpense(cross(cur), id, alice.String(), "30", "dinner", "")

	// bob and carol each owe 10 GNOT; both pay alice; then the tab closes.
	sendToRealm(cur, bob, 10_000_000)
	Settle(cross(cur), id, alice.String())
	sendToRealm(cur, carol, 10_000_000)
	Settle(cross(cur), id, alice.String())

	testing.SetRealm(testing.NewUserRealm(alice))
	CloseTab(cross(cur), id)

	tab := getTab(id)
	if !tab.Closed {
		t.Fatal("tab should be closed")
	}
	if got := banker.NewReadonlyBanker().GetCoins(alice).AmountOf(Denom); got != 20_000_000 {
		t.Fatalf("alice should hold both settlements, got %d", got)
	}
	if len(tab.Settlements) != 2 {
		t.Fatalf("want 2 settlements, got %d", len(tab.Settlements))
	}
	if got := Render("tab/" + itoa(id)); !contains(got, "closed") {
		t.Fatalf("closed tab should render as closed:\n%s", got)
	}
}

func TestLeaveTab(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	id := CreateTab(cross(cur), "leave", "alice")
	testing.SetRealm(testing.NewUserRealm(carol))
	JoinTab(cross(cur), id, "carol")
	LeaveTab(cross(cur), id)
	if len(getTab(id).Members) != 1 {
		t.Fatal("carol should have left")
	}
}

func TestRender(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	id := CreateTab(cross(cur), "Rooftop <dinner>", "alice")
	testing.SetRealm(testing.NewUserRealm(bob))
	JoinTab(cross(cur), id, "bob")
	testing.SetRealm(testing.NewUserRealm(alice))
	AddExpense(cross(cur), id, alice.String(), "30", "pizza | beer", "")

	home := Render("")
	if !contains(home, "RoundTab") || !contains(home, "Rooftop (dinner)") {
		t.Fatalf("home page should list the tab:\n%s", home)
	}
	page := Render("tab/" + itoa(id))
	for _, want := range []string{"Rooftop (dinner)", "Who owes what", "pizza / beer", "Settle up", "alice", "GNOT"} {
		if !contains(page, want) {
			t.Fatalf("tab page missing %q:\n%s", want, page)
		}
	}
	if got := Render("tab/999"); !contains(got, "404") {
		t.Fatalf("unknown tab should 404:\n%s", got)
	}
	if got := Render("nope"); !contains(got, "404") {
		t.Fatalf("unknown path should 404:\n%s", got)
	}
}

// --- rule tests, called directly so panics stay inside the test frame ---

func fresh() *Tab {
	now := time.Unix(1_800_000_000, 0)
	return &Tab{
		ID:        1,
		Name:      "test tab",
		Creator:   alice,
		CreatedAt: now,
		Members: []Member{
			{Addr: alice, Name: "alice", JoinedAt: now},
			{Addr: bob, Name: "bob", JoinedAt: now},
			{Addr: carol, Name: "carol", JoinedAt: now},
		},
	}
}

func TestCreateTabRules(t *testing.T) {
	n := len(tabs)
	defer func() { tabs = tabs[:n] }()

	defer expectPanic(t, "tab name is required")
	createTab(alice, "   ", "alice", time.Now())
}

func TestJoinRules(t *testing.T) {
	tab := fresh()

	defer expectPanic(t, "already a member of this tab")
	joinTab(tab, bob, "bob", time.Now())
}

func TestJoinClosedTabRule(t *testing.T) {
	tab := fresh()
	tab.Closed = true

	defer expectPanic(t, "tab is closed")
	joinTab(tab, dave, "dave", time.Now())
}

func TestJoinFullTabRule(t *testing.T) {
	tab := fresh()
	tab.Members = make([]Member, MaxMembers)

	defer expectPanic(t, "tab is full")
	joinTab(tab, dave, "dave", time.Now())
}

func TestAddExpenseRulesTable(t *testing.T) {
	cases := []struct {
		name   string
		caller address
		payer  address
		amount int64
		parts  string
		want   string
	}{
		{"non-member caller", dave, alice, 5_000_000, "", "caller is not a member of this tab"},
		{"non-member payer", alice, dave, 5_000_000, "", "payer is not a member of this tab"},
		{"zero amount", alice, alice, 0, "", "amount must be positive"},
		{"unknown participant", alice, alice, 5_000_000, alice.String() + "," + dave.String(), "participant is not a member of this tab"},
		{"duplicate participant", alice, alice, 5_000_000, alice.String() + "," + alice.String(), "participant listed twice"},
	}
	for _, c := range cases {
		tab := fresh()
		func() {
			defer expectPanic(t, c.want)
			addExpense(tab, c.caller, c.payer, c.amount, "memo", c.parts, time.Now())
		}()
	}
}

func TestAddExpenseRemainder(t *testing.T) {
	tab := fresh()
	addExpense(tab, alice, alice, 10, "penny", "", time.Now())
	shares := tab.Expenses[0].Shares
	if shares[0] != 4 || shares[1] != 3 || shares[2] != 3 {
		t.Fatalf("remainder should go to the first participants: %v", shares)
	}
	var sum int64
	for _, s := range shares {
		sum += s
	}
	if sum != 10 {
		t.Fatalf("shares must sum to 10, got %d", sum)
	}
}

func TestExpenseLimit(t *testing.T) {
	tab := fresh()
	tab.Expenses = make([]Expense, MaxExpenses)

	defer expectPanic(t, "expense limit")
	addExpense(tab, alice, alice, 1_000_000, "x", "", time.Now())
}

func TestSettlementRules(t *testing.T) {
	cases := []struct {
		name   string
		from   address
		to     address
		amount int64
		want   string
	}{
		{"self", alice, alice, 1, "cannot settle with yourself"},
		{"no coins", bob, alice, 0, "send some ugnot"},
		{"no debt", alice, bob, 10, "you do not owe anything"},
		{"overpay", bob, alice, 10_000_001, "amount is more than you owe"},
	}
	for _, c := range cases {
		tab := fresh()
		addExpense(tab, alice, alice, 30_000_000, "dinner", "", time.Now())
		func() {
			defer expectPanic(t, c.want)
			checkSettlement(tab, c.from, c.to, c.amount)
		}()
	}
}

func TestCloseRules(t *testing.T) {
	tab := fresh()
	addExpense(tab, alice, alice, 30_000_000, "dinner", "", time.Now())

	defer expectPanic(t, "only the tab creator can close it")
	closeTab(tab, bob)
}

func TestCloseUnsettled(t *testing.T) {
	tab := fresh()
	addExpense(tab, alice, alice, 30_000_000, "dinner", "", time.Now())

	defer expectPanic(t, "everyone must be settled up")
	closeTab(tab, alice)
}

func TestLeaveRules(t *testing.T) {
	tab := fresh()
	addExpense(tab, alice, alice, 30_000_000, "dinner", "", time.Now())

	defer expectPanic(t, "settle your balance")
	leaveTab(tab, bob)
}

func TestLeaveKeepsPayerHistory(t *testing.T) {
	tab := fresh()
	addExpense(tab, alice, alice, 9_000_000, "snack", "", time.Now())
	// Make alice even by hand so only the history rule can stop her.
	tab.Settlements = append(tab.Settlements,
		Settlement{From: bob, To: alice, Amount: 3_000_000},
		Settlement{From: carol, To: alice, Amount: 3_000_000},
	)
	if netFor(tab, alice) != 0 {
		t.Fatalf("setup: alice should be even, net %d", netFor(tab, alice))
	}

	defer expectPanic(t, "you have expenses on this tab")
	leaveTab(tab, alice)
}

func TestLeaveKeepsParticipantHistory(t *testing.T) {
	tab := fresh()
	addExpense(tab, alice, alice, 30_000_000, "dinner", "", time.Now())
	// Settle bob up by hand so the balance rule cannot be what stops him: his
	// only remaining tie to the tab is the share he already consumed.
	tab.Settlements = append(tab.Settlements, Settlement{From: bob, To: alice, Amount: 10_000_000})
	if netFor(tab, bob) != 0 {
		t.Fatalf("setup: bob should be even, net %d", netFor(tab, bob))
	}

	defer expectPanic(t, "you have a share on this tab")
	leaveTab(tab, bob)
}

func TestBalancesTable(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	id := CreateTab(cross(cur), "table", "alice")
	testing.SetRealm(testing.NewUserRealm(bob))
	JoinTab(cross(cur), id, "bob")
	testing.SetRealm(testing.NewUserRealm(alice))
	AddExpense(cross(cur), id, alice.String(), "30", "round", "")
	AddExpense(cross(cur), id, bob.String(), "12.5", "taxi", "")

	rows := Balances(id)
	if len(rows) != 2 {
		t.Fatalf("want 2 rows, got %d", len(rows))
	}
	if TotalSpent(id) != 42_500_000 {
		t.Fatalf("total spent: %d", TotalSpent(id))
	}
	var net int64
	for _, r := range rows {
		net += r.Net
	}
	if net != 0 {
		t.Fatalf("net balances must cancel out, got %d", net)
	}
	if rows[0].Paid != 30_000_000 || rows[1].Paid != 12_500_000 {
		t.Fatalf("paid column wrong: %+v", rows)
	}
	if rows[0].Net != 8_750_000 || rows[1].Net != -8_750_000 {
		t.Fatalf("net column wrong: %+v", rows)
	}
}

func TestParseAmount(t *testing.T) {
	cases := []struct {
		in   string
		want int64
		ok   bool
	}{
		{"1", 1_000_000, true},
		{"12.5", 12_500_000, true},
		{"0.000001", 1, true},
		{"20.000000", 20_000_000, true},
		{" 3.25 ", 3_250_000, true},
		{"0", 0, false},
		{"-1", 0, false},
		{"1.2345678", 0, false},
		{"abc", 0, false},
		{"1.2.3", 0, false},
		{"", 0, false},
	}
	for _, c := range cases {
		got, err := ParseAmount(c.in)
		if c.ok && err != nil {
			t.Fatalf("%q: unexpected error %v", c.in, err)
		}
		if !c.ok && err == nil {
			t.Fatalf("%q: expected an error, got %d", c.in, got)
		}
		if c.ok && got != c.want {
			t.Fatalf("%q: want %d, got %d", c.in, c.want, got)
		}
	}
}

func TestFormatAmount(t *testing.T) {
	cases := []struct {
		in   int64
		want string
	}{
		{0, "0.00"},
		{1, "0.000001"},
		{12_500_000, "12.50"},
		{20_000_000, "20.00"},
		{-3_250_000, "-3.25"},
	}
	for _, c := range cases {
		if got := FormatAmount(c.in); got != c.want {
			t.Fatalf("%d: want %q, got %q", c.in, c.want, got)
		}
	}
}

func TestCleanLine(t *testing.T) {
	if got := cleanLine("  a\n b\t c ", 40); got != "a b c" {
		t.Fatalf("cleanLine = %q", got)
	}
	if got := cleanLine("pizza | beer", 40); got != "pizza / beer" {
		t.Fatalf("pipes must not break tables: %q", got)
	}
	long := ""
	for i := 0; i < 100; i++ {
		long += "x"
	}
	if got := cleanLine(long, 20); len(got) != 20 {
		t.Fatalf("length cap not applied: %d", len(got))
	}
}

func TestReceipt(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	id := CreateTab(cross(cur), "Friday at the Tavern", "alice")
	testing.SetRealm(testing.NewUserRealm(bob))
	JoinTab(cross(cur), id, "bob")
	testing.SetRealm(testing.NewUserRealm(alice))
	AddExpense(cross(cur), id, alice.String(), "30", "Round 1: four pints", "")

	page := Render("tab/" + itoa(id) + "/receipt")
	for _, want := range []string{"```", "THE ROUND TAB", "Friday at the Tavern", "TOTAL", "30.00 GNOT", "SETTLE UP", "bob -> alice"} {
		if !contains(page, want) {
			t.Fatalf("receipt missing %q:\n%s", want, page)
		}
	}
	// every receipt line inside the card is the same width
	for _, line := range splitLines(page) {
		if len(line) > 1 && (line[0] == '|' || line[0] == '+') && runeLen(line) != receiptWidth+2 {
			t.Fatalf("ragged receipt line %q (%d)", line, runeLen(line))
		}
	}
}

func splitLines(s string) []string {
	out := []string{}
	cur := ""
	for i := 0; i < len(s); i++ {
		if s[i] == '\n' {
			out = append(out, cur)
			cur = ""
			continue
		}
		cur += string(s[i])
	}
	return append(out, cur)
}

func TestAddExpenseSplitUneven(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	id := CreateTab(cross(cur), "lobster night", "alice")
	testing.SetRealm(testing.NewUserRealm(bob))
	JoinTab(cross(cur), id, "bob")

	testing.SetRealm(testing.NewUserRealm(alice))
	AddExpenseSplit(cross(cur), id, alice.String(), "lobster and fries", alice.String()+","+bob.String(), "22,5.5")

	tab := getTab(id)
	if tab.Expenses[0].Amount != 27_500_000 {
		t.Fatalf("total should be 27.5 GNOT, got %d", tab.Expenses[0].Amount)
	}
	if got := NetBalance(id, alice); got != 5_500_000 {
		t.Fatalf("alice paid 27.5 and ate 22, so she is owed 5.5, got %d", got)
	}
	if got := NetBalance(id, bob); got != -5_500_000 {
		t.Fatalf("bob owes 5.5, got %d", got)
	}
	if got := Render("tab/" + itoa(id)); !contains(got, "22.00") {
		t.Fatalf("the page should show the explicit shares:\n%s", got)
	}
}

func TestAddExpenseSplitRules(t *testing.T) {
	tab := fresh()
	cases := []struct {
		name   string
		parts  string
		amounts string
		want   string
	}{
		{"no amounts", alice.String(), "", "an amount is required"},
		{"too few amounts", alice.String() + "," + bob.String(), "5", "every participant needs exactly one amount"},
		{"bad amount", alice.String(), "abc", "invalid share amount"},
		{"zero amount", alice.String(), "0", "invalid share amount"},
		// Positions must correspond: one side may not silently skip a slot the
		// other side is using.
		{"empty participant slot", alice.String() + ",," + bob.String(), "1,2,3", "every participant needs exactly one amount"},
		{"empty amount slot", alice.String() + "," + bob.String(), "1,", "every participant needs exactly one amount"},
	}
	for _, c := range cases {
		func() {
			defer expectPanic(t, c.want)
			addExpenseSplit(tab, alice, alice, "memo", c.parts, c.amounts, time.Now())
		}()
	}
}

// TestAddExpenseSplitTrailingComma pins the one tolerated asymmetry: a trailing
// comma on both sides is an empty slot on both sides, so the lists still line up.
func TestAddExpenseSplitTrailingComma(t *testing.T) {
	tab := fresh()
	parts := alice.String() + "," + bob.String() + ","
	amounts := "4,6,"
	id := addExpenseSplit(tab, alice, alice, "ribs", parts, amounts, time.Now())
	exp := tab.Expenses[id-1]
	if len(exp.Participants) != 2 || len(exp.Shares) != 2 {
		t.Fatalf("want 2 participants and 2 shares, got %d and %d", len(exp.Participants), len(exp.Shares))
	}
	if exp.Participants[0] != alice || exp.Participants[1] != bob {
		t.Fatalf("participants misaligned: %v", exp.Participants)
	}
	if exp.Shares[0] != 4_000_000 || exp.Shares[1] != 6_000_000 {
		t.Fatalf("shares misaligned: %v", exp.Shares)
	}
}

// --- helpers ---

func contains(s, sub string) bool {
	return len(sub) == 0 || indexOf(s, sub) >= 0
}

func indexOf(s, sub string) int {
	for i := 0; i+len(sub) <= len(s); i++ {
		if s[i:i+len(sub)] == sub {
			return i
		}
	}
	return -1
}

func expectPanic(t *testing.T, want string) {
	t.Helper()
	r := recover()
	if r == nil {
		t.Fatalf("expected panic %q, got none", want)
	}
	got := ""
	switch v := r.(type) {
	case string:
		got = v
	case error:
		got = v.Error()
	default:
		got = "non-string panic"
	}
	if !contains(got, want) {
		t.Fatalf("expected panic containing %q, got %q", want, got)
	}
}

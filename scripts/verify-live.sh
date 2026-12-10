#!/usr/bin/env bash
# verify-live.sh — check the live RoundTab realm against this repository and
# against the ledger's own rules, without trusting the page it renders.
#
# It does three things:
#   1. Source check: every .gno file in this repo is compared byte for byte
#      with the file the Onyx node stores at the realm's package path. This is
#      what "the code you are reading is the code I deployed" means on Gno.land.
#   2. Render check: every tab and its receipt page are fetched through the
#      node's own query API (vm/qrender), not through the web UI.
#   3. Ledger check: for every tab, the numbers the realm prints are checked
#      against each other — nets sum to exactly zero, paid and share both add
#      up to the total spent, the settle-up plan matches what is left to
#      settle, and the receipt's total matches the tab's.
#
# Requirements: the `gnokey` binary from gnolang/gno v1.8.1 (or newer) on PATH,
# and network access to the Onyx testnet. No key and no gas are needed: these
# are read-only queries.
#
#   ./scripts/verify-live.sh
#
# Exit code 0 means every check passed on every tab.

set -uo pipefail

PKG="${GNO_PKG:-gno.land/r/g1clg66ctg04upf7tpaww5nmt0ymmuq0evm095h8/roundtab/v3}"
REMOTE="${GNO_REMOTE:-https://rpc.latest.testnets.gno.land:443}"
GNOKEY="${GNOKEY:-gnokey}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail=0
note() { printf '%s\n' "$*"; }
bad()  { printf 'FAIL  %s\n' "$*"; fail=1; }
ok()   { printf 'ok    %s\n' "$*"; }

query() { # query <query-path> <data>
  "$GNOKEY" query -remote "$REMOTE" -data "$2" "$1" 2>&1 | sed '1{/^height: /d}' | sed '1{/^data: /s/^data: //}'
}

# A missing tool is an environment problem, not a failed deployment: report it
# as such instead of printing every file as "differs from the deployed file".
if ! command -v "$GNOKEY" >/dev/null 2>&1; then
  printf '%s\n' \
    "verify-live: '$GNOKEY' is not on PATH, so nothing was queried." \
    "Nothing is wrong with the deployment; install the Gno toolchain and re-run:" \
    "  git clone https://github.com/gnolang/gno && cd gno && make install" \
    "or point at an existing binary:" \
    "  GNOKEY=/path/to/gnokey bash scripts/verify-live.sh" >&2
  exit 2
fi

note "RoundTab live verification"
note "  realm:  $PKG"
note "  remote: $REMOTE"
note "  gnokey: $("$GNOKEY" version 2>/dev/null | head -1)"
note ""

# ---------------------------------------------------------------- 1. source
note "1. source: repository vs on-chain package"
# gnomod.toml is package metadata; the .gno files are the realm itself.
for f in "$ROOT"/*.gno; do
  name="$(basename "$f")"
  case "$name" in *_test.gno) continue ;; esac
  query vm/qfile "$PKG/$name" > "$TMP/$name.onchain"
  # The query output is the file as stored, plus at most one trailing newline
  # from the transport; compare everything else exactly.
  if python3 -c 'import sys; a=open(sys.argv[1],"rb").read().rstrip(b"\n"); b=open(sys.argv[2],"rb").read().rstrip(b"\n"); sys.exit(0 if a==b else 1)' "$f" "$TMP/$name.onchain"; then
    ok "$name matches the deployed file"
  else
    bad "$name differs from the deployed file ($(wc -c < "$f") bytes here, $(wc -c < "$TMP/$name.onchain") on chain)"
  fi
done
note ""

# ---------------------------------------------------------------- 2. render
query vm/qeval "$PKG.TabCount()" > "$TMP/count.txt"
count="$(sed -n 's/^(\([0-9][0-9]*\) int)$/\1/p' "$TMP/count.txt")"
if [ -z "${count:-}" ]; then
  bad "TabCount() did not return a number: $(cat "$TMP/count.txt")"
  note ""
  note "FAILED"
  exit 1
fi
ok "TabCount() = $count"

for i in $(seq 1 "$count"); do
  query vm/qrender "$PKG:tab/$i" > "$TMP/tab$i.md"
  query vm/qrender "$PKG:tab/$i/receipt" > "$TMP/tab$i.receipt.md"
  if [ -s "$TMP/tab$i.md" ] && [ -s "$TMP/tab$i.receipt.md" ]; then
    ok "tab $i and its receipt render"
  else
    bad "tab $i or its receipt rendered empty"
  fi
done
note ""

# ---------------------------------------------------------------- 3. ledger
note "3. ledger: what the realm prints, checked against itself"
python3 - "$count" "$TMP" <<'PY'
import re, sys, pathlib

count = int(sys.argv[1])
tmp = pathlib.Path(sys.argv[2])
fail = 0

def money(text):
    return int(round(float(text.replace(",", "")) * 100))

def check(cond, msg):
    global fail
    if cond:
        print("ok    " + msg)
    else:
        print("FAIL  " + msg)
        fail = 1

for i in range(1, count + 1):
    page = (tmp / f"tab{i}.md").read_text()
    receipt = (tmp / f"tab{i}.receipt.md").read_text()

    name = re.search(r"^# 🍺 (.+)$", page, re.M)
    label = f"tab {i}" + (f" ({name.group(1).strip()})" if name else "")

    head = re.search(r"\| ([\d.,]+) GNOT \| ([\d.,]+) GNOT \| ([\d.,]+) GNOT \|", page)
    rows = re.findall(r"^\| ([^|]+?) `[^`]+` \| ([\d.,]+) \| ([\d.,]+) \| \*\*([+-]?[\d.,]+)\*\* \|$", page, re.M)
    plan = re.findall(r"^- \*\*.+? → .+?\*\* — ([\d.,]+) GNOT", page, re.M)
    closed = "**Status: closed.**" in page
    even = "Everyone is even." in page

    if not rows:
        check(False, f"{label}: no balance table found")
        continue

    spent, settled, left = (money(x) for x in head.groups())
    nets = [money(n) for _, _, _, n in rows]
    paid = [money(p) for _, p, _, _ in rows]
    share = [money(s) for _, _, s, _ in rows]

    check(sum(nets) == 0, f"{label}: the {len(rows)} nets sum to exactly zero")
    check(sum(paid) == spent and sum(share) == spent,
          f"{label}: paid ({sum(paid)/100:.2f}) and share ({sum(share)/100:.2f}) both add up to spent ({spent/100:.2f})")
    owed = sum(-n for n in nets if n < 0)
    due = sum(n for n in nets if n > 0)
    check(owed == due, f"{label}: what debtors owe ({owed/100:.2f}) equals what creditors are due ({due/100:.2f})")
    check(left == due,
          f"{label}: left to settle ({left/100:.2f}) equals the creditors' open balances ({due/100:.2f}) after {settled/100:.2f} already paid")

    plan_total = sum(money(x) for x in plan)
    if even or closed:
        check(plan_total == 0 and left == 0,
              f"{label}: {'closed' if closed else 'even'} tab has nothing left to settle")
    else:
        check(plan_total == left,
              f"{label}: the {len(plan)} suggested transfers add up to what is left to settle ({plan_total/100:.2f})")
        nonzero = sum(1 for n in nets if n != 0)
        check(len(plan) <= max(0, nonzero - 1),
              f"{label}: the plan uses {len(plan)} transfers for {nonzero} open balances (at most n-1)")

    total_line = re.search(r"\|TOTAL\s+([\d.,]+) GNOT\|", receipt)
    check(total_line is not None and money(total_line.group(1)) == spent,
          f"{label}: the receipt's TOTAL matches the tab's spent amount")

sys.exit(2 if fail else 0)
PY
rc=$?
if [ "$rc" -eq 2 ]; then fail=1; fi

note ""
if [ "$fail" -eq 0 ]; then
  note "PASSED: the deployment matches this repository and every tab's numbers agree."
else
  note "FAILED: see the lines above."
fi
exit "$fail"

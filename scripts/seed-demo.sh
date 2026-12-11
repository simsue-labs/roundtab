#!/usr/bin/env bash
# Build a demo tab on an already deployed RoundTab, so the tab link has a real
# ledger in it. Four people, four expenses, one settle-up.
#
#   GNOKEY_PASS=… ./scripts/seed-demo.sh alice bob carol dave
#
# The four key names must exist in the keyring (GNOKEY_HOME) and hold a little
# ugnot for gas. Amounts below are in GNOT strings.
set -euo pipefail

GNOKEY=${GNOKEY:-./gnokey}
GNOKEY_HOME=${GNOKEY_HOME:-$HOME/.config/gno}
REMOTE=${REMOTE:-https://rpc.latest.testnets.gno.land:443}
CHAINID=${CHAINID:-onyx-1}
PKGPATH=${PKGPATH:-gno.land/r/simsue/roundtab}

: "${GNOKEY_PASS:?set GNOKEY_PASS to the keyring passphrase}"
KEY_ALICE=${1:?usage: seed-demo.sh <alice-key> [bob-key] [carol-key] [dave-key]}
KEY_BOB=${2:-bob}
KEY_CAROL=${3:-carol}
KEY_DAVE=${4:-dave}

call() { # call <key> <func> <args...>
  local key=$1 func=$2
  shift 2
  local args=()
  for a in "$@"; do args+=(-args "$a"); done
  printf '%s\n' "$GNOKEY_PASS" | "$GNOKEY" maketx call \
    --home "$GNOKEY_HOME" --insecure-password-stdin \
    -pkgpath "$PKGPATH" -func "$func" "${args[@]}" \
    -gas-fee 1000000ugnot -gas-wanted 3000000 \
    -broadcast -chainid "$CHAINID" -remote "$REMOTE" "$key"
  sleep 2
}

addr() {
  printf '%s\n' "$GNOKEY_PASS" | "$GNOKEY" list --home "$GNOKEY_HOME" --insecure-password-stdin \
    | grep -E "^[0-9]+\. $1 " | sed -E 's/.*addr: (g1[0-9a-z]+).*/\1/'
}

A=$(addr "$KEY_ALICE"); B=$(addr "$KEY_BOB"); C=$(addr "$KEY_CAROL"); D=$(addr "$KEY_DAVE")
echo "alice=$A"; echo "bob=$B"; echo "carol=$C"; echo "dave=$D"

TAB_NAME=${TAB_NAME:-"Friday at the Tavern"}
call "$KEY_ALICE" CreateTab "$TAB_NAME" "alice"
call "$KEY_BOB"   JoinTab 1 "bob"
call "$KEY_CAROL" JoinTab 1 "carol"
call "$KEY_DAVE"  JoinTab 1 "dave"

call "$KEY_ALICE" AddExpense 1 "$A" "32.40" "Round 1: four pints" ""
call "$KEY_BOB"   AddExpense 1 "$B" "18.60" "Taxi from the station" ""
call "$KEY_CAROL" AddExpense 1 "$C" "9.00"  "Fries for the table" ""
call "$KEY_DAVE"  AddExpense 1 "$D" "45.00" "Dinner tab" ""

echo
echo "tab is live at: /r/${PKGPATH#gno.land/}:tab/1"

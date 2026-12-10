#!/usr/bin/env bash
# Deploy (or redeploy) RoundTab to a Gno network.
#
#   GNOKEY_PASS=… ./scripts/deploy.sh
#
# Environment:
#   GNOKEY        path to the gnokey binary              (default: ./gnokey)
#   GNOKEY_HOME   keyring directory                       (default: ~/.config/gno)
#   KEY_NAME      signing key                             (default: deploy)
#   REMOTE        RPC endpoint                            (default: onyx testnet)
#   CHAINID       chain id                                (default: onyx-1)
#   GAS_FEE       fee per gas                             (default: 1ugnot)
#   GAS_WANTED    gas limit                               (default: 30000000)
#   PKGPATH       package path                            (default: gno.land/r/simsue/roundtab)
set -euo pipefail

GNOKEY=${GNOKEY:-./gnokey}
GNOKEY_HOME=${GNOKEY_HOME:-$HOME/.config/gno}
KEY_NAME=${KEY_NAME:-deploy}
REMOTE=${REMOTE:-https://rpc.latest.testnets.gno.land:443}
CHAINID=${CHAINID:-onyx-1}
GAS_FEE=${GAS_FEE:-1ugnot}
GAS_WANTED=${GAS_WANTED:-30000000}
PKGPATH=${PKGPATH:-gno.land/r/simsue/roundtab}

: "${GNOKEY_PASS:?set GNOKEY_PASS to the keyring passphrase}"

echo "network : $CHAINID ($REMOTE)"
echo "package : $PKGPATH"
echo "key     : $KEY_NAME in $GNOKEY_HOME"
echo

# The realm is deployed from a staging copy: the package takes the .gno files
# and gnomod.toml, never the tests, so what is on chain is what gno test ran on.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp "$(dirname "$0")"/../*.gno "$(dirname "$0")"/../gnomod.toml "$STAGE"/
rm -f "$STAGE"/*_test.gno
echo "staged: $(ls "$STAGE" | tr '\n' ' ')"
echo

printf '%s\n' "$GNOKEY_PASS" | "$GNOKEY" maketx addpkg \
  --home "$GNOKEY_HOME" \
  --insecure-password-stdin \
  -pkgpath "$PKGPATH" \
  -pkgdir "$STAGE" \
  -gas-fee "$GAS_FEE" \
  -gas-wanted "$GAS_WANTED" \
  -broadcast \
  -chainid "$CHAINID" \
  -remote "$REMOTE" \
  "$KEY_NAME"

echo
echo "query the realm:"
echo "  $GNOKEY query vm/qrender -remote $REMOTE -data \"$PKGPATH:\""

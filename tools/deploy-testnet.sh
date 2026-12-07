#!/bin/bash
# Deploy proofmark and the lab realm to the Onyx testnet, then run one hunt of each kind and read the pages back.
# Needs: gno tools on PATH, the gnokey key KEY, its password in PWFILE. Run from the repository root.
set -uo pipefail
KEY=${KEY:-proofmark}
PWFILE=${PWFILE:-$HOME/lanes/gnome/keys/key.pw}
RPC=${RPC:-https://rpc.onyx.testnets.gno.land:443}
CHAIN=${CHAIN:-onyx-1}
ADDR=$(gnokey list | sed -n "s/.*$KEY (local) - addr: \(g1[a-z0-9]*\).*/\1/p" | head -1)
[ -n "$ADDR" ] || { echo "key $KEY not found"; exit 1; }
PKG=gno.land/p/$ADDR/proofmark
LAB=gno.land/r/$ADDR/proofmarklab

tx() {
  gnokey maketx "$@" -gas-fee 2000000ugnot -broadcast -chainid "$CHAIN" -remote "$RPC" \
    -insecure-password-stdin "$KEY" < <(cat "$PWFILE"; echo) 2>&1 | grep -v "^Enter password" | grep -v "^$" | cut -c1-200
}
render() {
  gnokey query vm/qrender -data "$1" -remote "$RPC" 2>&1 | sed -n '/^data:/,$p' | sed 's/^data: //'
}
deployed() {
  gnokey query vm/qfile -data "$1" -remote "$RPC" 2>&1 | grep -q "gnomod.toml"
}

echo "== balance before: $(gnokey query bank/balances/$ADDR -remote "$RPC" 2>&1 | sed -n 's/^data: //p')"
if deployed "$PKG"; then echo "== $PKG already deployed"; else
  echo "== deploy $PKG"; tx addpkg -pkgpath "$PKG" -pkgdir ./p/proofmark -gas-wanted 80000000
  sleep 8
fi
if deployed "$LAB"; then echo "== $LAB already deployed"; else
  echo "== deploy $LAB"; tx addpkg -pkgpath "$LAB" -pkgdir ./r/proofmarklab -gas-wanted 80000000
  sleep 8
fi
deployed "$PKG" && deployed "$LAB" || { echo "deployment not visible yet; stop here"; exit 1; }

echo "== Hunt(7)";       tx call -pkgpath "$LAB" -func Hunt -args 7 -gas-wanted 300000000
echo "== HuntFixed(7)";  tx call -pkgpath "$LAB" -func HuntFixed -args 7 -gas-wanted 600000000
sleep 6
echo "== recent hunts"; render "$LAB:" | sed -n '/^## Recent hunts/,/^## Use it/p'
echo "== hunt page";    render "$LAB:hunt/1" | head -22
echo "== balance after: $(gnokey query bank/balances/$ADDR -remote "$RPC" 2>&1 | sed -n 's/^data: //p')"

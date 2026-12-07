#!/bin/bash
# Run proofmark and its lab realm on a local gnodev chain, the way they run on a testnet: deploy both
# packages, send signed Hunt and HuntFixed transactions, and print the rendered pages.
# Needs: gno tools on PATH, GNOROOT set, a gnokey key named by KEY, its password in the file PWFILE.
# Usage: local-chain-check.sh   (run from the repository root)
set -uo pipefail
KEY=${KEY:-proofmark}
PWFILE=${PWFILE:-$HOME/lanes/gnome/keys/key.pw}
ADDR=$(gnokey list | sed -n "s/.*$KEY (local) - addr: \(g1[a-z0-9]*\).*/\1/p" | head -1)
[ -n "$ADDR" ] || { echo "key $KEY not found in gnokey"; exit 1; }
LAB=gno.land/r/$ADDR/proofmarklab
RPC=127.0.0.1:26657
LOG=$(mktemp)

gnodev local -root "$GNOROOT" -no-watch -no-web -add-account "$ADDR=100000000000ugnot" -deploy-key "$ADDR" \
  ./p/proofmark ./r/proofmarklab > "$LOG" 2>&1 &
NODE=$!
trap 'kill $NODE 2>/dev/null; wait $NODE 2>/dev/null' EXIT

for i in $(seq 60); do
  gnokey query vm/qrender -data "$LAB:" -remote "$RPC" >/dev/null 2>&1 && break
  sleep 2
done
if ! gnokey query vm/qrender -data "$LAB:" -remote "$RPC" >/dev/null 2>&1; then
  echo "the lab realm did not come up; last node output:"; tail -n 25 "$LOG"; exit 1
fi
echo "== node is up, lab realm deployed at $LAB"

call() {
  gnokey maketx call -pkgpath "$LAB" -func "$1" -args "$2" -gas-fee 1000000ugnot -gas-wanted "$3" \
    -broadcast -chainid dev -remote "$RPC" -insecure-password-stdin "$KEY" < <(cat "$PWFILE"; echo) 2>&1 \
    | grep -v "^Enter password" | tail -n 12 | cut -c1-220
}
echo "== Hunt(7)";       call Hunt 7 300000000
echo "== Hunt(2026)";    call Hunt 2026 300000000
echo "== HuntFixed(7)";  call HuntFixed 7 600000000

echo "== home page"
gnokey query vm/qrender -data "$LAB:" -remote "$RPC" 2>&1 | sed -n '/^data:/,$p' | sed 's/^data: //' | head -40
echo "== hunt 1"
gnokey query vm/qrender -data "$LAB:hunt/1" -remote "$RPC" 2>&1 | sed -n '/^data:/,$p' | sed 's/^data: //' | head -24

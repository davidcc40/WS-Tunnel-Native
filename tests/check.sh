#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
for f in client/*.sh client/wsnative43; do sh -n "$f";done
for f in server/*.sh server/wnctl server/red;do bash -n "$f";done
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export PYTHONDONTWRITEBYTECODE=1
gcc -O2 -Wall -Werror server/server.c -o "$tmp/server" -lssl -lcrypto
gcc -O2 -Wall client/wstun.c -o "$tmp/wstun" -lssl -lcrypto
"$tmp/wstun" comparar examples/absoluto.json.example vpn.example.org vpn.example.org
(cd "$tmp"; bash "$OLDPWD/server/cert.sh" vpn.example.org)
python3 server/preflight.py "$tmp/server" "$tmp" vpn.example.org
gcc -O2 -DMOCK server/server.c -o "$tmp/server-test" -lssl -lcrypto
gcc -O2 -DMOCK client/wstun.c -o "$tmp/client-test" -lssl -lcrypto
python3 tests/tunnel.py "$tmp"
sh tests/watchdog.sh
for f in b310/*.sh b310/auto/*.sh b310/src/*.sh;do sh -n "$f";done
for f in setup.sh package.sh panel/*.sh;do bash -n "$f";done
python3 panel/pruebas.py "$tmp/wstun"
(cd panel && sha256sum -c SHA256SUMS)
(cd b310 && sha256sum -c SHA256SUMS)
python3 tests/boot.py

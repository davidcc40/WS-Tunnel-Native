#!/bin/sh
# Simula tres pérdidas de ping sin tocar el estado de red del equipo.
set -eu
cd "$(dirname "$0")/.."
grep -q 'procd_set_param respawn 3600 10 0' client/wsnative43
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/test" <<'SH'
set -eu
pid=$$
tag=test
WN_ID=1
calls=0
pause_native(){ [ "$1" = 10 ]; }
nft(){ echo test; }
ping(){ calls=$((calls+1)); [ "$calls" -le 3 ] || exit 9; return 1; }
die(){ [ "$calls" = 3 ] && [ "$1" = 'Tres comprobaciones fallidas' ] || exit 2; exit 0; }
SH
sed -n '/^fails=0/,$p' client/cliente.sh | sed 's|/sys/class/net/wstun0|/dev/null|' >>"$tmp/test"
grep -q '^while kill' "$tmp/test"
sh "$tmp/test"
echo 'OK watchdog simulado'

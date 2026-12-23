#!/system/bin/sh
set -eu
umask 077
cd /online/b310-nuevo/configs
bb=/system/bin/busybox
[ -s conexion.conf ] && [ -s server.crt ] && [ "$("$bb" wc -c <secret)" -eq 32 ] || { echo 'Copy the exported profile first';exit 1; }
cfg(){ "$bb" awk -v k="$1" 'index($0,k"=")==1{sub(/\r$/,"");print substr($0,length(k)+2);n++}END{if(n!=1)exit 1}' conexion.conf; }
id=$(cfg ID)
dom=$(cfg DOMINIO)
case "$id" in [2-9]|[12][0-9]|3[0-2]) ;; *) echo 'Expected a router ID from 2 through 32';exit 1;; esac
printf 'Entry host (press Enter to keep HOST): '
read -r entry
[ -n "$entry" ] || entry=$(cfg HOST)
for h in "$entry" "$dom";do
 case "$h" in ''|-*|*[!0-9a-zA-Z.-]*) echo 'Invalid hostname';exit 1;;esac
done
tmp=$("$bb" mktemp -d ./prep.XXXXXX)
trap '"$bb" rm -rf "$tmp"' EXIT
printf 'DOMINIO=%s\nHOST=%s\nRUTA=/\nPUERTO=443\nMODO=ws\nID=%s\n' "$dom" "$entry" "$id" >"$tmp/conexion.conf"
"$bb" cat >"$tmp/absoluto.json" <<JSON
{
    "host": "$entry",
    "port": 443,
    "sni": "$dom",
    "payload": "GET wss://$dom/ HTTP/1.1\r\nHost: $entry\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n\r\n"
}
JSON
../wstun comparar "$tmp/absoluto.json" "$dom" "$entry"
"$bb" mv "$tmp/absoluto.json" .
"$bb" mv "$tmp/conexion.conf" .
"$bb" chmod 600 secret server.crt absoluto.json conexion.conf

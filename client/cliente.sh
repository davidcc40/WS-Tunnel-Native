#!/bin/sh
set -eu
umask 077
die(){ echo "$*" >&2; exit 1; }
base=/root/ws-native43
cd "$base/configs"
bin="$base/wstun"
action=${1:-verificar}
case "$action" in verificar|iniciar) ;; *) die 'Usa verificar o iniciar';; esac
loader=$(cat "$base/loader")
[ -x "$loader" ] && [ -x "$bin" ] || die 'Falta el cargador musl o wstun'
[ -s secret ] && [ -s conexion.conf ] || die 'Configuración incompleta'
export NATIVE_JSON="$base/configs/absoluto.json"
for cmd in ip nft nslookup ping;do command -v "$cmd" >/dev/null || die "Falta $cmd";done
[ -c /dev/net/tun ] || die 'Falta kmod-tun'
ip -4 rule show >/dev/null || die 'Instala ip-full'
nft list chain inet fw4 forward >/dev/null || die 'Requiere fw4'
[ -r "$NATIVE_JSON" ] || die "Falta $NATIVE_JSON"
ca="$base/configs/server.crt"
[ -s "$ca" ] || die 'Falta server.crt'
cfg(){ awk -v name="$1" 'index($0,name"=")==1{sub(/\r$/,""); print substr($0,length(name)+2);n++}END{if(n!=1)exit 1}' "$base/configs/conexion.conf" || die "Revisa $1"; }
WN_ID=$(cfg ID)
case "$WN_ID" in [1-9]|[12][0-9]|3[0-2]) ;; *) die 'ID incorrecto';; esac
export WN_ID
dom=$(cfg DOMINIO)
http=$(cfg HOST)
ruta=$(cfg RUTA)
port=$(cfg PUERTO)
mode=$(cfg MODO)
validar_dns(){
 case "$1" in ''|*[!a-zA-Z0-9.-]*|.*|*.|*..*|-*|*-) die 'Dominio incorrecto. Escribe solo el nombre DNS';; esac
 [ "${#1}" -le 253 ] || die 'Dominio largo'
 printf '%s\n' "$1" | awk -F. 'NF<2{exit 1}{for(i=1;i<=NF;i++)if(length($i)>63||$i~/^-/||$i~/-$/)exit 1}' || die 'Nombre DNS incorrecto'
}
validar_dns "$dom"
if [ -z "$http" ]; then http=$dom; fi
validar_dns "$http"
echo "[Perfil] Router $WN_ID | SNI y certificado $dom"
[ "$ruta" = / ] || die 'Estos perfiles usan RUTA=/'
[ "$mode" = ws ] || die 'Se requiere MODO=ws'
"$loader" "$bin" comparar "$NATIVE_JSON" "$dom" "$http"
endpoint=$("$loader" "$bin" destino "$NATIVE_JSON" "$dom" "$http")
target=${endpoint% *}
[ "${endpoint##* }" = "$port" ] || die 'Puerto diferente al del perfil'
dev=$(ip -4 route show default | awk '$1=="default"{for(i=2;i<NF;i++)if($i=="dev"){print $(i+1);exit}}')
case "$dev" in ''|tun*|wg*|wstun*|br-lan) die 'Revisa la WAN o detén la VPN anterior';; esac
echo "[WAN] $dev"
if ip -4 route show | grep -Eq "^(0\.0\.0\.0|128\.0\.0\.0)/1 |^10\.90\.$WN_ID\.";then die 'Conflicto de rutas. Detén la VPN anterior';fi
case "$target" in
 *[!0-9.]*)
 reply=$(nslookup "$target" 2>&1) || :
 ips=$(printf '%s\n' "$reply" | awk '/^Name[[:space:]]*:/{f=1;next} f&&/^Address/{for(i=2;i<=NF;i++)if($i~/^[0-9.]+$/&&split($i,a,"[.]")==4&&!seen[$i]++)print $i}')
 ;;
 *) ips=$target;;
esac
[ -n "$ips" ] || die 'Sin IPv4 para el servidor. Revisa DNS WAN'
[ "$(cat /proc/sys/net/ipv4/ip_forward)" = 1 ] || die 'Falta ip_forward'
lans=$(ip -4 route show dev br-lan | awk '$1~/^[0-9.]+\/[0-9]+$/ && /scope link/ && $1!="0.0.0.0/0"{if(!seen[$1]++) {printf "%s%s",sep,$1;sep=", "}}')
[ -n "$lans" ] || die 'Esperando IPv4 en br-lan'
lan="{ $lans }"
echo "[A7] LAN $lans"
if [ "$action" = iniciar ];then
 [ ! -e /sys/class/net/wstun0 ] || die 'Ya existe wstun0'
fi
pid=''
sleeper=''
applied=0;rt=0;r1=0;r2=0
tag=wsnative43_$$
cleanup(){
 trap - EXIT INT TERM HUP
 if [ "$action" = iniciar ];then rm -f /var/run/wsnative43.ready;fi
 set +e
 [ -z "$bundle" ] || rm -f "$bundle"
 [ "$r2" = 0 ] || ip -4 rule del pref 11041 iif br-lan lookup 39040
 [ "$r1" = 0 ] || ip -4 rule del pref 11040 iif br-lan lookup main suppress_prefixlength 0
 [ "$rt" = 0 ] || ip -4 route del default dev wstun0 table 39040 2>/dev/null
 if [ "$applied" = 1 ];then
  nft -a list chain inet fw4 forward | awk -v t="$tag" 'index($0,t)&&$(NF-1)=="handle"{print $NF}' | while read -r h; do
   nft delete rule inet fw4 forward handle "$h"
  done
  nft delete table ip native40
 fi
 if [ -n "$sleeper" ];then kill "$sleeper" 2>/dev/null;wait "$sleeper" 2>/dev/null;fi
 if [ -n "$pid" ];then kill "$pid" 2>/dev/null;wait "$pid" 2>/dev/null;fi
 echo '[A7] Sesión finalizada'
}
bundle=""
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
pause_native(){
 sleep "$1" &
 sleeper=$!
 wait "$sleeper" || :
 sleeper=''
}
system_ca=/etc/ssl/certs/ca-certificates.crt
[ -s "$system_ca" ] || system_ca=/etc/ssl/cert.pem
if [ -s "$system_ca" ];then
 bundle=$(mktemp /tmp/wn-ca.XXXXXX)
 { cat "$ca"; echo; cat "$system_ca"; } >"$bundle"
 ca=$bundle
fi
for ipaddr in $ips;do
 case "$ipaddr" in 0.*|127.*|169.254.*|10.*|192.168.*|172.1[6-9].*|172.2[0-9].*|172.3[01].*|22[4-9].*|23?.*|24?.*|25?.*) continue;;esac
 route=$(ip -4 route get "$ipaddr") || continue
 echo "$route"
 source_ip=$(echo "$route"|awk -v d="$dev" '{for(i=1;i<NF;i++){if($i=="dev"&&$(i+1)==d)ok=1;if($i=="src")s=$(i+1)}}END{if(ok)print s}')
 [ -n "$source_ip" ] || continue
 if [ "$action" = verificar ];then echo 'Perfil, dependencias y ruta OK. Sin conexión todavía.';exit 0;fi
 NATIVE_SOURCE="$source_ip" WSTUN_WAN_IP="$ipaddr" "$loader" "$bin" client "$dev" "$port" "$ca" "$dom" "$ruta" "$http" ws &
 pid=$!
 ticks=0
 while kill -0 "$pid" 2>/dev/null;do
  if ip -4 addr show dev wstun0 2>/dev/null | grep -Fq "inet 10.90.$WN_ID.2/30 ";then break 2;fi
  ticks=$((ticks+1))
  [ "$ticks" -lt 70 ] || die 'Tiempo de conexión agotado'
  pause_native 1
 done
 rc=0
 wait "$pid" || rc=$?
 pid=''
 case "$rc" in 70|71|124) continue;; *) die "Conexión cerrada ($rc)";; esac
done
[ -n "$pid" ] || die "Sin destino por $dev"
ping -I wstun0 -c 2 -W 3 "10.90.$WN_ID.1" >/dev/null || die 'Sin respuesta del servidor'
rules=$(ip -4 rule show)
if echo "$rules"|grep -Eq '^(11040|11041):|lookup 39040'; then die 'Conflicto de reglas'; fi
[ -z "$(ip -4 route show table 39040 2>/dev/null || :)" ] || die 'Tabla 39040 ocupada'
if nft list table ip native40 >/dev/null 2>&1;then die 'Ya existe wsnative43';fi
nft -f - <<NFT
add table ip native40
add chain ip native40 post { type nat hook postrouting priority 95; policy accept; }
add rule ip native40 post oifname "wstun0" ip saddr $lan masquerade
add chain ip native40 wstun_mss { type filter hook forward priority -150; policy accept; }
add rule ip native40 wstun_mss oifname "wstun0" tcp flags & syn == syn tcp option maxseg size > 1360 tcp option maxseg size set 1360
add rule ip native40 wstun_mss iifname "wstun0" tcp flags & syn == syn tcp option maxseg size > 1360 tcp option maxseg size set 1360
insert rule inet fw4 forward iifname "br-lan" oifname "wstun0" ip saddr $lan ct state new,established,related counter accept comment "$tag"
insert rule inet fw4 forward iifname "wstun0" oifname "br-lan" ip daddr $lan ct state established,related counter accept comment "$tag"
NFT
applied=1
ip -4 route add default dev wstun0 table 39040
rt=1
ip -4 rule add pref 11040 iif br-lan lookup main suppress_prefixlength 0
r1=1
ip -4 rule add pref 11041 iif br-lan lookup 39040
r2=1
echo "$$" > /var/run/wsnative43.ready
echo "[A7] VPN ACTIVA en br-lan para $lans"
fails=0
while kill -0 "$pid" 2>/dev/null && [ -e /sys/class/net/wstun0 ]; do
 pause_native 10
 kill -0 "$pid" 2>/dev/null || break
 nft list chain inet fw4 forward | grep -Fq "$tag" || die 'fw4 se recargó'
 nft list table ip native40 >/dev/null || die 'Falta tabla NAT'
 if ping -I wstun0 -c 1 -W 4 "10.90.$WN_ID.1" >/dev/null 2>&1;then fails=0;else
  fails=$((fails+1))
  [ "$fails" -lt 3 ] || die 'Tres comprobaciones fallidas'
 fi
done
die 'Se perdió el túnel'

#!/system/bin/sh
set -eu
umask 077
cd /online/b310
bb=/system/bin/busybox
base=$PWD
bin=$base/wstun
die(){ echo "[B310] $*" >&2;exit 1; }
mode=${1:-lan}
lan=192.168.8.0/24
router=192.168.8.1
case "$mode" in
 estado)
  ip addr show dev wstun0 || :
  ip rule show
  ip route show table 143 || :
  "$bb" ls /sys/class/net/br0/brif/ 2>/dev/null || :
  iptables -nvL FORWARD | "$bb" grep wstun0 || :
  iptables -t nat -nvL POSTROUTING | "$bb" grep wstun0 || :
  exit 0;;
 lan|acoplar) ;;
 *) die 'Usa lan, acoplar o estado';;
esac
cd configs
for f in conexion.conf absoluto.json secret server.crt; do
 [ -s "$f" ] || die "Falta configs/$f"
done
[ "$("$bb" wc -c < secret)" -eq 32 ] || die 'secret debe tener 32 bytes'
cfg(){ "$bb" awk -v k="$1" 'index($0,k"=")==1{sub(/\r$/,"");print substr($0,length(k)+2);n++}END{if(n!=1)exit 1}' conexion.conf; }
WN_ID=$(cfg ID)
export WN_ID
case "$WN_ID" in [2-9]|[12][0-9]|3[0-2]) ;; *) die 'Usa un ID libre entre 2 y 32. Se reserva 1 al Archer.';; esac

tunnel_up(){
 ip addr show dev wstun0 2>/dev/null | "$bb" grep -Fq "10.90.$WN_ID.2/30"
}
[ "$(cat /proc/sys/net/ipv4/ip_forward)" = 1 ] || die 'Falta reenvío IPv4'
ip addr show dev br0 | "$bb" grep -Fq '192.168.8.1/24' || die 'Se esperaba br0 con 192.168.8.1/24'
rules=$(ip rule show) || die 'ip rule no disponible'
if echo "$rules" | "$bb" grep -Eq '^[[:space:]]*(10429|10430|10431):|lookup 143([[:space:]]|$)';then die 'Reglas 10429-10431 o tabla 143 en uso. Revisa estado.';fi
routes=$(ip route show table 143) || die 'El firmware no permite consultar la tabla 143'
[ -z "$routes" ] || die 'Tabla 143 ocupada'
if [ "$mode" = acoplar ];then
 tunnel_up || die 'No se encontró la sesión temporal esperada'
else
dom=$(cfg DOMINIO)
entry=$(cfg HOST)
port=$(cfg PUERTO)
[ "$port" = 443 ] && [ "$(cfg RUTA)" = / ] && [ "$(cfg MODO)" = ws ] || die 'Revisa puerto, ruta y modo'
case "$entry" in ''|-*|*[!a-zA-Z0-9.-]*) die 'Revisa HOST';;esac
export NATIVE_JSON="$PWD/absoluto.json"
"$bin" comparar "$NATIVE_JSON" "$dom" "$entry"
[ "$("$bin" destino "$NATIVE_JSON" "$dom" "$entry")" = "$entry $port" ] || die 'Puerto diferente'
[ ! -e /sys/class/net/wstun0 ] || die 'wstun0 ocupado'
# El firmware puede resolver con ping aunque nslookup no funcione.
# -c 1 permite terminar incluso cuando la salida está almacenada en un búfer.
ping_addr(){
 "$bb" awk '
 function valid(a, v,k){
  if(split(a,v,"[.]")!=4)return 0
  for(k=1;k<=4;k++)if(v[k]!~/^[0-9]+$/ || length(v[k])>3 || v[k]+0>255)return 0
  return v[1]+0>0 && v[1]+0!=127 && v[1]+0<224
 }
 $1=="PING" {
  s=$0
  if(index(s,"(")>0 && index(s,")")>0){sub(/^[^(]*[(]/,"",s);sub(/[)].*$/,"",s)}
  else {s=$2;sub(/:$/,"",s)}
  if(valid(s))print s
  exit
 }'
}
ips=''
if command -v ping >/dev/null 2>&1;then
 echo '[DNS] Consultando HOST con ping del sistema...'
 ips=$(ping -c 1 "$entry" 2>&1 | ping_addr)
fi
if [ -z "$ips" ];then
 echo '[DNS] Probando ping de BusyBox...'
 ips=$("$bb" ping -c 1 "$entry" 2>&1 | ping_addr)
fi
[ -n "$ips" ] || die 'ping no entregó una IPv4 para el HOST del perfil. Comprueba el nombre con ping manual.'
echo '[DNS] IPv4 de HOST obtenida por ping'
fi
pid=''
rt=0;fwd=0;ret=0;nat=0;rule=0;ex=0;own=0;mo=0;mi=0
backend=state
nat_type=MASQUERADE
lock=/dev/.wn-b310-lan
"$bb" mkdir "$lock" 2>/dev/null || die 'Ya hay una sesión LAN o bloqueo pendiente. Revisa estado.'
echo "$$" > "$lock/pid"
forward_out(){
 iptables "$1" FORWARD -i br0 -o wstun0 -s "$lan" -j ACCEPT
}
forward_in(){
 if [ "$backend" = state ];then
  iptables "$1" FORWARD -i wstun0 -o br0 -d "$lan" -m state --state ESTABLISHED,RELATED -j ACCEPT
 else
  iptables "$1" FORWARD -i wstun0 -o br0 -d "$lan" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
 fi
}
masq(){
 if [ "$nat_type" = MASQUERADE ];then
  iptables -t nat "$1" POSTROUTING -s "$lan" -o wstun0 -j MASQUERADE
 else
  iptables -t nat "$1" POSTROUTING -s "$lan" -o wstun0 -j SNAT --to-source "10.90.$WN_ID.2"
 fi
}
mss(){
 iptables -t mangle "$1" FORWARD -i "$2" -o "$3" "$4" "$lan" -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1360
}
cleanup(){
 trap - EXIT INT HUP TERM
 "$bb" rm -f /dev/.wn43-watch/ready
 set +e
 [ "$rule" = 0 ] || ip rule del pref 10431 from "$lan" table 143
 [ "$ex" = 0 ] || ip rule del pref 10430 from "$lan" to "$lan" table main
 [ "$own" = 0 ] || ip rule del pref 10429 from "$router/32" table main
 [ "$rule" = 0 ] || ip route flush cache
 [ "$mi" = 0 ] || mss -D wstun0 br0 -d
 [ "$mo" = 0 ] || mss -D br0 wstun0 -s
 [ "$nat" = 0 ] || masq -D
 [ "$ret" = 0 ] || forward_in -D
 [ "$fwd" = 0 ] || forward_out -D
 [ "$rt" = 0 ] || ip route del default dev wstun0 table 143 2>/dev/null
 if [ -n "$pid" ];then kill "$pid" 2>/dev/null;wait "$pid" 2>/dev/null;fi
 "$bb" rm -f "$lock/pid"
 "$bb" rmdir "$lock"
 echo '[B310] Fin del modo LAN'
}
trap cleanup EXIT
trap 'exit 130' INT HUP TERM
if [ "$mode" = lan ];then
ca=server.crt
[ ! -s ca-bundle.pem ] || ca=ca-bundle.pem
for remote in $ips;do
 route=$(ip route get "$remote") || continue
 src=$(echo "$route"|"$bb" awk '{for(i=1;i<NF;i++){if($i=="dev"&&$(i+1)=="wan0")ok=1;if($i=="src")s=$(i+1)}}END{if(ok)print s}')
 [ -n "$src" ] || continue
 NATIVE_SOURCE="$src" WSTUN_WAN_IP="$remote" "$bin" client wan0 "$port" "$ca" "$dom" / "$entry" ws &
 pid=$!
 if [ ! -s /dev/.wn43-inicio ];then
  "$bb" awk '{printf "%.0f\n",$1*100}' /proc/uptime > /dev/.wn43-inicio.$$ && "$bb" mv -f /dev/.wn43-inicio.$$ /dev/.wn43-inicio || :
 fi
 n=0
 while kill -0 "$pid" 2>/dev/null;do
  if ip addr show dev wstun0 2>/dev/null | "$bb" grep -Fq "10.90.$WN_ID.2/30";then break 2;fi
  n=$((n+1));[ "$n" -le 70 ] || die 'Timeout'
  "$bb" sleep 1
 done
 wait "$pid" || :
 pid=''
done
[ -n "$pid" ] || die 'No hay sesión por wan0'
fi
gw=10.90.$WN_ID.1
"$bb" ping -I wstun0 -c 2 -W 4 "$gw" || die 'No responde la puerta de enlace'
ip route add default dev wstun0 table 143 || die 'No se pudo crear la ruta en tabla 143'
rt=1
forward_out -I || die 'Fallo FORWARD hacia TUN'
fwd=1
if ! forward_in -I 2>/dev/null;then
 backend=conntrack
 forward_in -I || die 'Falta state o conntrack para el tráfico de retorno'
fi
ret=1
if ! masq -I 2>/dev/null;then
 nat_type=SNAT
 masq -I || die 'No hay MASQUERADE ni SNAT'
fi
nat=1
if mss -I br0 wstun0 -s 2>/dev/null;then mo=1;fi
if mss -I wstun0 br0 -d 2>/dev/null;then mi=1;fi
if [ "$mo$mi" != 11 ];then echo '[B310] Aviso: TCPMSS no se aplicó en ambas direcciones';fi
ip rule add pref 10429 from "$router/32" table main || die 'Fallo al conservar la ruta del router'
own=1
ip rule add pref 10430 from "$lan" to "$lan" table main || die 'Fallo al conservar la LAN'
ex=1
ip rule add pref 10431 from "$lan" table 143 || die 'Fallo al activar el túnel para la LAN'
rule=1
ip route flush cache || :
echo "[B310] LAN IPv4 activa: $lan en br0 por wstun0 ($nat_type)"
check_fw=0
if forward_out -C >/dev/null 2>&1 && forward_in -C >/dev/null 2>&1 && masq -C >/dev/null 2>&1;then check_fw=1;fi
active=/dev/.wn43-watch/ready
ip rule show | "$bb" grep -Eq '^[[:space:]]*10431:.*(lookup|table) 143([[:space:]]|$)' || die 'No aparece la regla LAN'
ip route show table 143 | "$bb" grep -q wstun0 || die 'No aparece la ruta'
echo "$$" > "$active"
if [ ! -s /dev/.wn43-exito ];then
  "$bb" awk '{printf "%.0f\n",$1*100}' /proc/uptime > /dev/.wn43-exito.$$ && "$bb" mv -f /dev/.wn43-exito.$$ /dev/.wn43-exito || :
 fi
fails=0
checks=0
while tunnel_up;do
 kill -0 "$pid" 2>/dev/null || die 'Terminó wstun'
 "$bb" sleep 2
 checks=$((checks+1))
 [ "$checks" -ge 5 ] || continue
 checks=0
 ip rule show | "$bb" grep -Eq '^[[:space:]]*10431:.*(lookup|table) 143([[:space:]]|$)' || die 'Se perdió la regla LAN'
 ip route show table 143 | "$bb" grep -q wstun0 || die 'Se perdió la ruta'
 if [ "$check_fw" = 1 ];then
  forward_out -C >/dev/null 2>&1 && forward_in -C >/dev/null 2>&1 && masq -C >/dev/null 2>&1 || die 'Se perdió una regla de firewall'
 fi
 if "$bb" ping -I wstun0 -c 1 -W 4 "$gw" >/dev/null 2>&1;then
  fails=0
 else
  fails=$((fails+1))
  echo "[B310] Sin respuesta de $gw ($fails/3)"
  [ "$fails" -lt 3 ] || die 'Reconexión por pérdida de ping'
 fi
done
die 'Se cerró el túnel'

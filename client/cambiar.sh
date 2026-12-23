#!/bin/sh
set -eu
umask 077
base=/root/ws-native43
rid=$(sed -n "s/^ID=//p" "$base/configs/conexion.conf" | tr -d "\r")
old=/etc/init.d/wsnative
new=/etc/init.d/wsnative43
rc=/etc/rc.local
die(){ echo "$*" >&2;exit 1; }
[ -x "$old" ] && [ -x "$new" ] && [ -f "$rc" ] && [ ! -L "$rc" ] || die 'Revisa los servicios y rc.local'
sh -n "$rc"
edit_rc(){
 tmp=$(mktemp /etc/rc.local.XXXXXX)
 cp -p "$rc" "$tmp"
 awk -v op="$1" '
 op=="nuevo" && /^[ \t]*\/etc\/init.d\/wsnative[ \t]+start[ \t]*(&[ \t]*)?(#.*)?$/ {print "# wn43-off " $0; next}
 op=="anterior" {sub(/^# wn43-off /,"")}
 {print}' "$rc" >"$tmp"
 if [ "$1" = nuevo ] && sed 's/#.*//' "$tmp" | grep -Eq '/etc/init.d/wsnative[[:space:]]|/root/ws-native/cliente.sh';then
  rm -f "$tmp";die 'Se detectó un arranque personalizado en rc.local'
 fi
 sh -n "$tmp" && mv -f "$tmp" "$rc"
}
wait_off(){
 n=0
 while [ -e /sys/class/net/wstun0 ] || [ -e /var/run/wsnative43.ready ];do
  n=$((n+1));[ "$n" -le 30 ] || return 1
  sleep 1
 done
}
previous(){
 "$new" disable || :
 "$new" stop || :
 wait_off || die 'wstun0 sigue ocupado'
 edit_rc anterior
 if [ -f "$base/.old-enabled" ] || ! grep -Eq '^[[:space:]]*/etc/init.d/wsnative[[:space:]]+start' "$rc";then "$old" enable;fi
 "$old" start
 echo 'Se solicitó el inicio de wsnative. Se conserva la versión 4.3.'
}
case ${1:-} in
 anterior) previous;exit 0;;
 nuevo) ;;
 *) die 'Usa nuevo o anterior';;
esac
if "$new" enabled && [ -s /var/run/wsnative43.ready ];then echo '4.3 ya activa';exit 0;fi
if "$old" enabled;then touch "$base/.old-enabled";fi
"$old" stop || :
wait_off || die 'Detén la prueba temporal con Ctrl+C'
trap 'trap - EXIT; previous' EXIT
trap 'exit 1' HUP INT TERM
"$new" start
n=0
while [ "$n" -lt 90 ];do
 if [ -s /var/run/wsnative43.ready ] && ip -4 rule show | grep -q 'lookup 39040' && ping -I wstun0 -c 1 -W 3 10.90.$rid.1 >/dev/null 2>&1;then
  edit_rc nuevo
  if "$old" enabled;then "$old" disable;fi
  "$new" enable
  "$new" enabled
  trap - EXIT HUP INT TERM
  echo 'OK 4.3 activa en br-lan y habilitada al arranque. Servicio anterior conservado.'
  exit 0
 fi
 n=$((n+1));sleep 1
done
die 'No se confirmó la VPN nueva. Restaurando la anterior.'

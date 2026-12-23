#!/system/bin/sh
set -u
umask 077
PATH=/system/bin:/system/xbin:/sbin:/bin:/usr/bin:/usr/sbin:$PATH
export PATH
bb=/system/bin/busybox
shell=/system/bin/sh
base=/online/b310
dir=$base/auto
run=/dev/.wn43-watch
log=/dev/wn43.log
cmd=$dir/control.sh
cd "$dir" || exit 1
msg(){ echo "[$("$bb" date '+%Y-%m-%d %H:%M:%S')] $*" >>"$log"; }
running(){
 [ -s "$run/pid" ] || return 1
 p=$("$bb" cat "$run/pid") || return 1
 case "$p" in *[!0-9]*|''|0|1) return 1;;esac
 kill -0 "$p" 2>/dev/null && "$bb" tr '\000' ' ' <"/proc/$p/cmdline" 2>/dev/null | "$bb" grep -Fq "$cmd vigilar"
}
ready(){
 running && [ -s "$run/ready" ] && ip addr show dev wstun0 2>/dev/null | "$bb" grep -Fq 'inet 10.90.'
}
stop_watch(){
 if running;then
  kill -TERM "$p" || return 1
  n=0
  while running;do
   n=$((n+1));[ "$n" -lt 40 ] || { echo 'El supervisor tarda en salir. Consulta el log.';return 1; }
   "$bb" sleep 1
  done
 fi
 echo 'Supervisor detenido'
}
start_watch(){
 if running;then echo "Supervisor running PID $p";return 0;fi
 if [ -e /sys/class/net/wstun0 ] || [ -d /dev/.wn-b310-lan ];then
  echo 'Primero detén el túnel de prueba con Ctrl+C';return 1
 fi
 ( trap '' HUP; exec "$shell" "$cmd" vigilar ) </dev/null >/dev/null 2>&1 &
 "$bb" sleep 1
 running || { echo 'No inició el supervisor. Revisa /dev/wn43.log';return 1; }
 echo "Supervisor running PID $p"
}
case "${1:-estado}" in
 iniciar) start_watch;exit $?;;
 detener) stop_watch;exit $?;;
 reiniciar) stop_watch && start_watch;exit $?;;
 listo) ready;exit $?;;
 log) "$bb" tail -n 45 "$log";exit $?;;
 estado)
  if running;then echo "Watchdog running PID $p";else echo 'Watchdog stopped';fi
  if ready;then echo 'IPv4 LAN active';else echo 'Tunnel LAN not ready';fi
  if "$bb" grep -Fq '# BEGIN WN43 B310' /system/etc/autorun.sh;then echo 'Autostart configured';else echo 'Autostart disabled';fi
  "$bb" awk '$2=="/system"{print "/system " $4}' /proc/mounts
  ip addr show dev wstun0 2>/dev/null || :
  ip rule show | "$bb" grep -E '10429:|10430:|10431:' || :
  [ ! -f "$log" ] || "$bb" tail -n 10 "$log"
  exit 0;;
 vigilar) ;;
 *) echo 'Usa iniciar, detener, reiniciar, estado o log';exit 1;;
esac
if ! "$bb" mkdir "$run" 2>/dev/null;then
 "$bb" sleep 2
 running && exit 0
 [ ! -d /dev/.wn-b310-lan ] || exit 1
 "$bb" rm -f "$run/pid" "$run/ready"
 "$bb" rmdir "$run" 2>/dev/null && "$bb" mkdir "$run" || exit 1
fi
child=''
finish(){
 trap - EXIT
 trap '' TERM INT HUP
 if [ -n "$child" ];then kill -TERM "$child" 2>/dev/null || :; wait "$child" 2>/dev/null || :;fi
 msg 'Watchdog stopped'
 "$bb" rm -f "$run/ready" "$run/pid"
 "$bb" rmdir "$run" 2>/dev/null || :
}
trap finish EXIT
trap 'exit 0' TERM INT
trap '' HUP
echo "$$" > "$run/pid"
msg 'Watchdog iniciado'
pause(){
 "$bb" sleep "$1" &
 child=$!
 wait "$child" || :
 child=''
}
while :;do
 if [ -s "$log" ] && [ "$("$bb" wc -c <"$log")" -gt 65536 ];then "$bb" mv -f "$log" "$log.1";fi
 if ! ip route show | "$bb" grep -Eq '^default .*dev wan0([[:space:]]|$)' ||
    ! ip addr show dev br0 2>/dev/null | "$bb" grep -Fq '192.168.8.1/24' ||
    [ ! -c /dev/net/tun ];then
  msg 'Esperando wan0, br0 y TUN'
  pause 10
  continue
 fi
 "$bb" rm -f "$run/ready"
 msg 'Iniciando sesión'
 "$shell" "$dir/sesion.sh" lan >>"$log" 2>&1 &
 child=$!
 wait "$child"
 rc=$?
 child=''
 "$bb" rm -f "$run/ready"
 msg "Sesión finalizada ($rc). Nuevo intento en 10 s"
 pause 10
done

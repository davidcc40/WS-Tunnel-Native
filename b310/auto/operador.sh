#!/system/bin/sh
umask 077
PATH=/system/bin:/system/xbin:/sbin:/bin:/usr/bin:/usr/sbin:$PATH
export PATH
bb=/system/bin/busybox
dir=/online/b310/auto
off=$dir/operador.off
run=/dev/.wn43-lte
log=/dev/wn43-lte.log
start=/dev/.wn43-inicio
ok=/dev/.wn43-exito
note(){ echo "$("$bb" date) $*" >>"$log"; }
enabled(){ [ -r "$dir/operador.sh" ] && [ ! -e "$off" ] && [ ! -L "$off" ]; }
now(){ "$bb" awk '{printf "%.0f\n",$1*100}' /proc/uptime; }
case "${1:-estado}" in
 desactivar) : >"$off" || exit 1;echo 'Boot reboot disabled';exit 0;;
 activar) "$bb" rm -f "$off" || exit 1;echo 'Enabled on next boot';exit 0;;
 estado)
  if enabled;then echo '40 s boot check enabled';else echo 'Boot reboot disabled';fi
  if [ -f "$run/40s" ];then "$bb" tail -n 10 "$log";else echo 'Pending next boot';fi
  exit 0;;
 vigilar) ;;
 *) exit 1;;
esac
enabled || exit 0
"$bb" mkdir "$run" 2>/dev/null || exit 0
: >"$run/40s"
begin=$(now) || exit 1
note 'Waiting for wstun client'
first=''
while enabled;do
 t=$(now) || exit 1
 if [ -z "$first" ] && [ -s "$start" ];then
  read -r first <"$start" || exit 1
  case "$first" in ''|*[!0-9]*) exit 1;;esac
  note 'Client started. Waiting up to 40 s for ping and LAN'
 fi
 if [ -n "$first" ];then
  if [ -s "$ok" ];then
   read -r done_at <"$ok" || exit 1
   case "$done_at" in ''|*[!0-9]*) exit 1;;esac
   if [ "$done_at" -ge "$first" ] && [ "$((done_at-first))" -le 4000 ];then
    note "Remote ping and LAN confirmed in $(((done_at-first+99)/100)) s. Boot check complete"
    exit 0
   fi
  fi
  if [ "$((t-first))" -ge 4000 ];then
   note 'Se agotaron los 40 s sin confirmar ping y LAN'
   break
  fi
 elif [ "$((t-begin))" -ge 33000 ] && [ ! -s "$start" ];then
  note 'El cliente no llegó a arrancar en 330 s'
  break
 fi
 "$bb" sleep 1 || exit 1
done
while enabled;do
 "$bb" awk '$2=="/system"&&$4~/(^|,)ro(,|$)/{ok=1}END{exit !ok}' /proc/mounts || { note 'Reinicio omitido. Revisar /system';exit 1; }
 note 'Requesting reboot'
 "$bb" sync
 enabled || break
 /system/bin/reboot || "$bb" reboot
 "$bb" sleep 60 || exit 1
done
note 'Reinicio cancelado'

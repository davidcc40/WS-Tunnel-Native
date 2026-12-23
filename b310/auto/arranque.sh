#!/system/bin/sh
set -eu
umask 077
bb=/system/bin/busybox
shell=/system/bin/sh
base=/online/b310
dir=$base/auto
file=/system/etc/autorun.sh
tmp=/system/etc/.wn43-autorun.$$
mark='# BEGIN WN43 B310'
end='# END WN43 B310'
die(){ echo "[B310] $*" >&2;exit 1; }
flag(){
 "$bb" awk -v opt="$1" '$2=="/system"{n=split($4,a,",");for(i=1;i<=n;i++)if(a[i]==opt)ok=1}END{exit !ok}' /proc/mounts
}
remount(){
 mount -o "remount,$1" /system 2>/dev/null || "$bb" mount -o "remount,$1" /system || return 1
 flag "$1"
}
[ "$("$bb" id -u)" = 0 ] || die 'Ejecuta como root'
[ -f "$file" ] && [ ! -L "$file" ] || die 'Falta autorun.sh regular. No se modificó /system.'
flag ro || flag rw || die 'No se encontró /system como montaje independiente'
"$shell" -n "$file" || die 'El autorun original no pasa sh -n'
cd "$dir"
work=$("$bb" mktemp -d "$dir/.tmp.XXXXXX")
touched=0
finish(){
 rc=$?
 trap - EXIT
 trap '' HUP INT TERM
 set +e
 if [ "$touched" = 1 ];then
  "$bb" rm -f "$tmp"
  "$bb" sync
  if ! flag ro;then remount ro || :;fi
  if flag ro;then echo '[B310] /system verificado en solo lectura'
  else echo 'ATENCIÓN: ejecuta mount -o remount,ro /system y comprueba /proc/mounts';rc=1;fi
 fi
 "$bb" rm -rf "$work"
 exit "$rc"
}
trap finish EXIT
trap 'exit 1' INT HUP TERM
"$bb" cp -p "$file" "$work/before"
sum(){ "$bb" sha256sum "$1" | "$bb" awk '{print $1}'; }
same(){ [ "$(sum "$1")" = "$(sum "$2")" ]; }
case "${1:-}" in
 activar)
  "$shell" "$dir/control.sh" listo || die "Primero confirma la LAN del túnel"
  cat >"$work/block" <<'BLOCK'
# BEGIN WN43 B310
(
 trap '' HUP
 /system/bin/busybox sleep 15
 n=0
 while [ "$n" -lt 90 ];do
  if [ -r /online/b310/auto/control.sh ];then
   exec /system/bin/sh /online/b310/auto/control.sh iniciar
  fi
  n=$((n+1))
  /system/bin/busybox sleep 2
 done
) </dev/null >/dev/null 2>&1 &
# END WN43 B310
BLOCK
  "$bb" awk '/exec .*control.sh iniciar/{print "   /system/bin/sh /online/b310/auto/operador.sh vigilar </dev/null >/dev/null 2>&1 &"}{print}' "$work/block" >"$work/new"
  if "$bb" grep -Fqx "$mark" "$file";then
   "$bb" awk -v a="$mark" -v z="$end" '
   $0==a{n++;inside=1}
   inside{print}
   $0==z{if(!inside)exit 1;inside=0}
   END{if(n!=1||inside)exit 1}' "$file" >"$work/current" || die 'Bloque incorrecto'
   if same "$work/current" "$work/new";then echo 'Arranque LTE ya instalado';exit 0;fi
   same "$work/current" "$work/block" || die 'Bloque personalizado. Sin cambios.'
   "$bb" awk -v a="$mark" -v z="$end" 'NR==FNR{b=b $0 "\n";next}
   $0==a{printf "%s",b;inside=1}
   !inside{print}
   $0==z{inside=0}' "$work/new" "$file" >"$work/after"
  else
   if "$bb" grep -Eq '/online/b310/|wn43-watch|END WN43 B310' "$file";then die 'Arranque preexistente. Sin cambios.';fi
     "$bb" awk 'NR==FNR{b=b $0 "\n";next}
  FNR==1 && /^#!/ {print;printf "%s",b;done=1;next}
  !done{printf "%s",b;done=1}{print}
  END{if(!done)printf "%s",b}' "$work/new" "$file" >"$work/after"
  fi
  ;;
 desactivar)
  if ! "$bb" grep -Fqx "$mark" "$file";then echo 'Arranque ya deshabilitado';exit 0;fi
  "$bb" awk -v start="$mark" -v stop="$end" '
  $0==start{a++;inside=1;next}
  $0==stop{if(!inside)exit 1;b++;inside=0;next}
  !inside{print}
  END{if(a!=1||b!=1||inside)exit 1}' "$file" >"$work/after" || die 'Marcadores incorrectos. Sin cambios.'
  ;;
 *) die 'Usa activar o desactivar';;
esac
"$shell" -n "$work/after" || die 'El candidato no es válido'
if [ -f /sys/fs/selinux/enforce ] && [ "$(cat /sys/fs/selinux/enforce)" = 1 ];then
 die 'SELinux aplicando políticas. Verifica el contexto antes de editar autorun.'
fi
backup=$("$bb" mktemp "$dir/autorun.prev.XXXXXX")
"$bb" cp "$work/before" "$backup"
"$bb" chmod 600 "$backup"
same "$backup" "$file" || die 'Cambió el original. Sin cambios.'
echo "Respaldo: $backup"
[ ! -e "$tmp" ] && [ ! -L "$tmp" ] || die 'Archivo temporal ocupado'
touched=1
if ! flag rw;then remount rw || die 'No se pudo habilitar escritura en /system';fi
"$bb" cp -p "$file" "$tmp"
cat "$work/after" >"$tmp"
"$shell" -n "$tmp"
same "$tmp" "$work/after" && same "$file" "$backup" || die 'No coinciden los archivos. Cancelado.'
"$bb" mv -f "$tmp" "$file"
same "$file" "$work/after" || die 'Error al verificar autorun.sh'
echo "[B310] autorun.sh actualizado ($1)"

#!/system/bin/sh
set -eu
cd /online/b310/auto
sh control.sh iniciar
n=0
while ! sh control.sh listo;do
 n=$((n+1))
 if [ "$n" -gt 90 ];then
  sh control.sh log || :
  echo 'Not ready. Check /online/b310/configs and retry sh /online/b310-nuevo/activar.sh'
  exit 1
 fi
 /system/bin/busybox sleep 1
done
sh arranque.sh activar
sh control.sh estado

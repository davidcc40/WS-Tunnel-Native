#!/system/bin/sh
set -eu
umask 077
bb=/system/bin/busybox
shell=/system/bin/sh
base=/online/b310
die(){ echo "$*" >&2;exit 1; }
cd /online/b310-nuevo
[ "$("$bb" id -u)" = 0 ] || die 'Root required'
"$bb" sha256sum -c SHA256SUMS
[ ! -e "$base" ] && [ ! -L "$base" ] || die 'Existing installation. Stopping.'
[ -f /system/etc/autorun.sh ] && [ ! -L /system/etc/autorun.sh ] || die 'Expected a regular autorun.sh file'
"$shell" -n /system/etc/autorun.sh
[ ! -e /sys/class/net/wstun0 ] && [ ! -d /dev/.wn-b310-lan ] || die 'Existing session'
[ -c /dev/net/tun ] || die 'Missing TUN'
for f in conexion.conf secret server.crt absoluto.json;do
 [ -s "configs/$f" ] && [ ! -L "configs/$f" ] || die "Missing configs/$f"
done
for f in auto/*.sh;do "$shell" -n "$f";done
"$bb" chmod 700 . configs wstun
"$shell" perfil.sh
case ${1:-} in ""|--boot-reboot) ;; *) die "Use sh instalar.sh [--boot-reboot]";; esac
stage=$("$bb" mktemp -d /online/.nuevo.XXXXXX)
trap '"$bb" rm -rf "$stage"' EXIT
"$bb" mkdir "$stage/auto" "$stage/configs"
"$bb" cp wstun "$stage/"
"$bb" cp auto/arranque.sh auto/control.sh auto/sesion.sh auto/operador.sh "$stage/auto/"
"$bb" cp configs/absoluto.json configs/conexion.conf configs/secret configs/server.crt "$stage/configs/"
if [ -s configs/ca-bundle.pem ];then "$bb" cp configs/ca-bundle.pem "$stage/configs/";fi
"$bb" chmod 700 "$stage/wstun" "$stage/auto/"*.sh
"$bb" chmod 600 "$stage/configs/"*
if [ "${1:-}" != --boot-reboot ];then : >"$stage/auto/operador.off"; echo "Automatic reboot disabled. Session reconnect is enabled.";fi
"$bb" mv "$stage" "$base"
trap - EXIT
"$shell" /online/b310-nuevo/activar.sh

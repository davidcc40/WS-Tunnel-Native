#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")"
die(){ echo "$*" >&2;exit 1; }
base=/root/ws-native43
service=/etc/init.d/wsnative43
src=${1:-/tmp/perfil}
arch=${2:-mips_24kc}
case "$src" in /*) ;;*) die 'Usa una ruta absoluta para el perfil';;esac
case "$arch" in ''|*[!A-Za-z0-9_-]*) die 'Arquitectura incorrecta';;esac
[ "$(id -u)" = 0 ] && [ -s /lib/functions/procd.sh ] || die 'Requires OpenWrt with procd and root'
[ ! -e "$base" ] && [ ! -e "$service" ] || die 'Existing installation. Stopping.'
[ ! -e /sys/class/net/wstun0 ] || die 'Stop the previous tunnel from the LAN'
for f in secret server.crt absoluto.json conexion.conf;do
 [ -s "$src/$f" ] && [ ! -L "$src/$f" ] || die "Check $src/$f"
done
[ "$(wc -c <"$src/secret")" -eq 32 ] || die 'secret must be 32 bytes'
dir=bin/$arch
[ -f "$dir/loader" ] || die "No hay binarios para $arch"
loader=$(cat "$dir/loader")
case "$loader" in /lib/ld-musl-*.so.1) ;;*) die 'Cargador inválido';;esac
[ -x "$loader" ] || die 'Incompatible musl loader'
abi=''
for v in 3 1.1;do
 if [ -s "/usr/lib/libssl.so.$v" ] && [ -s "/usr/lib/libcrypto.so.$v" ] && [ -s "$dir/client-$v" ];then abi=$v;break;fi
done
[ -n "$abi" ] || die 'No binary for the installed OpenSSL ABI'
tmp=$(mktemp -d /root/.native43.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/configs"
for f in secret server.crt absoluto.json conexion.conf;do
 cp "$src/$f" "$tmp/configs/$f"
 chmod 600 "$tmp/configs/$f"
done
cp "$dir/loader" estado.sh cliente.sh cambiar.sh "$tmp/"
cp "$dir/client-$abi" "$tmp/wstun"
chmod 700 "$tmp/wstun" "$tmp/cliente.sh" "$tmp/cambiar.sh"
sed "s|^base=/root/ws-native43$|base=$tmp|" cliente.sh >"$tmp/check.sh"
sh "$tmp/check.sh" verificar
rm "$tmp/check.sh"
mv "$tmp" "$base"
trap - EXIT
cp wsnative43 "$service"
chmod 755 "$service"
if [ -x /etc/init.d/wsnative ];then
 sh "$base/cambiar.sh" nuevo
else
 "$service" enable
 "$service" start
 echo 'Service enabled. Check with sh /root/ws-native43/estado.sh'
fi
